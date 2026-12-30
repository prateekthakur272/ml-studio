//! The process supervisor: the only code that starts, signals or reaps
//! processes (docs/ARCHITECTURE.md).

use std::collections::HashMap;
use std::io::{Read, Write};
use std::path::Path;
use std::process::Stdio;
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use portable_pty::{native_pty_system, CommandBuilder, MasterPty, PtySize};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::{broadcast, watch, Mutex as AsyncMutex};

use crate::buffer::{OutputBuffer, MAX_CHUNK};
use crate::error::{Result, SupervisorError};
use crate::group::{Group, Sig};
use crate::store::ProcessStore;
use crate::types::*;

const STOP_NONE: u8 = 0;
const STOP_REQUESTED: u8 = 1;
const STOP_TIMEOUT: u8 = 2;

#[derive(Debug, Clone)]
pub struct Config {
    /// Output kept per process (the newest is kept).
    pub output_bytes: usize,
    pub sample_interval: Duration,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            output_bytes: 8 * 1024 * 1024,
            sample_interval: Duration::from_secs(2),
        }
    }
}

pub(crate) enum Input {
    Pipe(AsyncMutex<Option<tokio::process::ChildStdin>>),
    Pty {
        writer: Mutex<Box<dyn Write + Send>>,
        master: Mutex<Box<dyn MasterPty + Send>>,
    },
    /// A process found after a restart: nothing can be sent to it.
    None,
}

pub(crate) struct Entry {
    pub(crate) info: Mutex<ProcessInfo>,
    pub(crate) output: Arc<OutputBuffer>,
    pub(crate) input: Input,
    pub(crate) stop: AtomicU8,
    pub(crate) group: Mutex<Option<Group>>,
    pub(crate) finished: watch::Sender<bool>,
    /// How long a requested stop waits before the group is killed.
    pub(crate) grace: Duration,
    pub(crate) log: Option<Arc<Mutex<std::fs::File>>>,
}

pub(crate) struct Inner {
    pub(crate) entries: RwLock<HashMap<ProcessId, Arc<Entry>>>,
    pub(crate) events: broadcast::Sender<ProcessInfo>,
    pub(crate) config: Config,
    /// The runtime the supervisor was made in. Stopping is a plain method (a desktop shell may call it from a
    /// thread that has no runtime, e.g. its main thread), so the work it starts must not depend on the caller's.
    pub(crate) runtime: tokio::runtime::Handle,
}

#[derive(Clone)]
pub struct Supervisor {
    pub(crate) inner: Arc<Inner>,
}

pub fn now_millis() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

impl Entry {
    /// Applies a state change if the table allows it; the new row is returned
    /// for publishing. An illegal move is a bug: it is logged and ignored.
    pub(crate) fn transition(
        &self,
        next: ProcessState,
        change: impl FnOnce(&mut ProcessInfo),
    ) -> Option<ProcessInfo> {
        let mut info = self.info.lock().unwrap();
        if info.state == next {
            return None;
        }
        if !info.state.can_become(next) {
            tracing::error!(id = %info.id, from = ?info.state, to = ?next, "refused an illegal process state change");
            return None;
        }
        info.state = next;
        info.dropped_bytes = self.output.dropped_bytes();
        change(&mut info);
        Some(info.clone())
    }
}

impl Supervisor {
    pub fn new(config: Config) -> Self {
        let (events, _) = broadcast::channel(512);
        let inner = Arc::new(Inner {
            entries: RwLock::new(HashMap::new()),
            events,
            config,
            runtime: tokio::runtime::Handle::current(),
        });
        let supervisor = Self { inner };
        supervisor.start_sampler();
        supervisor
    }

    /// A supervisor whose registry is also kept in `store`.
    pub fn with_store(config: Config, store: Arc<dyn ProcessStore>) -> Self {
        let supervisor = Self::new(config);
        crate::store::keep(&supervisor, store);
        supervisor
    }

    pub fn events(&self) -> broadcast::Receiver<ProcessInfo> {
        self.inner.events.subscribe()
    }

    pub(crate) fn publish(&self, info: ProcessInfo) {
        let _ = self.inner.events.send(info);
    }

    fn entry(&self, id: &str) -> Result<Arc<Entry>> {
        self.inner
            .entries
            .read()
            .unwrap()
            .get(id)
            .cloned()
            .ok_or_else(|| SupervisorError::NotFound(id.to_string()))
    }

    pub fn get(&self, id: &str) -> Result<ProcessInfo> {
        let entry = self.entry(id)?;
        let mut info = entry.info.lock().unwrap().clone();
        info.dropped_bytes = entry.output.dropped_bytes();
        Ok(info)
    }

    pub fn list(&self) -> Vec<ProcessInfo> {
        let mut all: Vec<ProcessInfo> = self
            .inner
            .entries
            .read()
            .unwrap()
            .values()
            .map(|e| {
                let mut info = e.info.lock().unwrap().clone();
                info.dropped_bytes = e.output.dropped_bytes();
                info
            })
            .collect();
        all.sort_by_key(|i| i.created_at);
        all
    }

    /// Output kept so far, and a receiver for the rest. Dropping the receiver
    /// does not affect the process.
    pub fn subscribe(&self, id: &str) -> Result<(Vec<Chunk>, broadcast::Receiver<Chunk>)> {
        Ok(self.entry(id)?.output.subscribe())
    }

    /// Resolves when the process has ended and its output was collected.
    pub async fn wait(&self, id: &str) -> Result<ProcessInfo> {
        let entry = self.entry(id)?;
        let mut done = entry.finished.subscribe();
        let _ = done.wait_for(|finished| *finished).await;
        self.get(id)
    }

    pub async fn spawn(&self, request: SpawnRequest) -> Result<ProcessId> {
        validate(&request)?;
        let id = uuid::Uuid::new_v4().to_string();
        let output = Arc::new(OutputBuffer::new(self.inner.config.output_bytes));
        let log = match &request.log_path {
            Some(path) => {
                if let Some(parent) = path.parent() {
                    tokio::fs::create_dir_all(parent).await?;
                }
                let file = std::fs::OpenOptions::new()
                    .create(true)
                    .append(true)
                    .open(path)?;
                Some(Arc::new(Mutex::new(file)))
            }
            None => None,
        };
        let info = ProcessInfo {
            id: id.clone(),
            parent_id: request.parent_id.clone(),
            pid: None,
            pid_started_at: None,
            process_type: request.process_type,
            command: request.command.clone(),
            args: request.args.clone(),
            working_directory: request.cwd.as_ref().map(|p| p.display().to_string()),
            environment_profile: request.environment_profile.clone(),
            owner_project_id: request.project_id.clone(),
            owner_job_id: request.job_id.clone(),
            backend: Backend::Local,
            state: ProcessState::Created,
            exit_code: None,
            exit_reason: None,
            created_at: now_millis(),
            started_at: None,
            exited_at: None,
            interactive: matches!(request.io, Io::Pty { .. }),
            log_path: request.log_path.as_ref().map(|p| p.display().to_string()),
            usage: None,
            dropped_bytes: 0,
        };
        self.publish(info.clone());

        let (finished, _) = watch::channel(false);
        let started = match request.io {
            Io::Pipes => start_pipes(&request),
            Io::Pty { rows, cols } => start_pty(&request, rows, cols),
        };
        let started = match started {
            Ok(s) => s,
            Err(error) => {
                // Recorded as a failed process so it shows in the list.
                let entry = Arc::new(Entry {
                    info: Mutex::new(info),
                    output,
                    input: Input::None,
                    stop: AtomicU8::new(STOP_NONE),
                    group: Mutex::new(None),
                    finished,
                    grace: request.grace,
                    log,
                });
                if let Some(row) = entry.transition(ProcessState::Starting, |_| {}) {
                    self.publish(row);
                }
                if let Some(row) = entry.transition(ProcessState::Failed, |i| {
                    i.exited_at = Some(now_millis());
                    i.exit_reason = Some(ExitReason::StartFailed {
                        message: error.to_string(),
                    });
                }) {
                    self.publish(row);
                }
                let _ = entry.finished.send_replace(true);
                self.inner.entries.write().unwrap().insert(id, entry);
                return Err(error);
            }
        };

        let pid = started.pid;
        let entry = Arc::new(Entry {
            info: Mutex::new(info),
            output: output.clone(),
            input: started.input,
            stop: AtomicU8::new(STOP_NONE),
            group: Mutex::new(Some(Group::of(pid))),
            finished,
            grace: request.grace,
            log,
        });
        for (state, change) in [
            (ProcessState::Starting, None),
            (ProcessState::Running, Some(pid)),
        ] {
            if let Some(row) = entry.transition(state, |i| {
                if let Some(pid) = change {
                    i.pid = Some(pid);
                    i.pid_started_at = process_start_time(pid);
                    i.started_at = Some(now_millis());
                }
            }) {
                self.publish(row);
            }
        }
        self.inner
            .entries
            .write()
            .unwrap()
            .insert(id.clone(), entry.clone());

        // Output readers, then the task that waits for the end.
        let mut readers = Vec::new();
        for (source, kind) in started.readers {
            readers.push(spawn_reader(source, kind, entry.clone()));
        }
        tokio::spawn(monitor(
            self.clone(),
            entry.clone(),
            started.wait,
            readers,
            request.reap_children,
        ));
        if let Some(limit) = request.timeout {
            let supervisor = self.clone();
            let entry = entry.clone();
            let grace = request.grace;
            let interactive = matches!(request.io, Io::Pty { .. });
            tokio::spawn(async move {
                tokio::time::sleep(limit).await;
                if !*entry.finished.borrow() {
                    let _ = entry.stop.compare_exchange(
                        STOP_NONE,
                        STOP_TIMEOUT,
                        Ordering::SeqCst,
                        Ordering::SeqCst,
                    );
                    supervisor.begin_stop(&entry, grace, interactive);
                }
            });
        }
        Ok(id)
    }

    /// Asks the process (and its whole group) to stop: a gentle signal first,
    /// then a kill after the grace period given at spawn.
    pub fn stop(&self, id: &str) -> Result<()> {
        let entry = self.entry(id)?;
        if *entry.finished.borrow() {
            return Ok(());
        }
        let _ = entry.stop.compare_exchange(
            STOP_NONE,
            STOP_REQUESTED,
            Ordering::SeqCst,
            Ordering::SeqCst,
        );
        let interactive = entry.info.lock().unwrap().interactive;
        self.begin_stop(&entry, entry.grace, interactive);
        Ok(())
    }

    /// Sends the process's whole group a keyboard interrupt (SIGINT), as Ctrl-C does: what it is running is asked to stop,
    /// the process itself is not. Not available on Windows, where nothing gentle can be sent to a process without a console.
    pub fn interrupt(&self, id: &str) -> Result<()> {
        let entry = self.entry(id)?;
        if *entry.finished.borrow() {
            return Err(SupervisorError::NotRunning);
        }
        #[cfg(unix)]
        {
            let Some(group) = *entry.group.lock().unwrap() else {
                return Err(SupervisorError::NotRunning);
            };
            group.signal(Sig::Interrupt);
            Ok(())
        }
        #[cfg(not(unix))]
        {
            Err(SupervisorError::Unsupported(
                "A running program cannot be interrupted on this system.".into(),
            ))
        }
    }

    /// Like `stop`, with a grace period of your choosing.
    pub fn stop_within(&self, id: &str, grace: Duration) -> Result<()> {
        let entry = self.entry(id)?;
        if *entry.finished.borrow() {
            return Ok(());
        }
        let _ = entry.stop.compare_exchange(
            STOP_NONE,
            STOP_REQUESTED,
            Ordering::SeqCst,
            Ordering::SeqCst,
        );
        let interactive = entry.info.lock().unwrap().interactive;
        self.begin_stop(&entry, grace, interactive);
        Ok(())
    }

    /// Ends the whole group now.
    pub fn kill(&self, id: &str) -> Result<()> {
        let entry = self.entry(id)?;
        if *entry.finished.borrow() {
            return Ok(());
        }
        let _ = entry.stop.compare_exchange(
            STOP_NONE,
            STOP_REQUESTED,
            Ordering::SeqCst,
            Ordering::SeqCst,
        );
        if let Some(row) = entry.transition(ProcessState::Stopping, |_| {}) {
            self.publish(row);
        }
        if let Some(group) = *entry.group.lock().unwrap() {
            group.kill();
        }
        Ok(())
    }

    fn begin_stop(&self, entry: &Arc<Entry>, grace: Duration, interactive: bool) {
        if let Some(row) = entry.transition(ProcessState::Stopping, |_| {}) {
            self.publish(row);
        }
        let Some(group) = *entry.group.lock().unwrap() else {
            return;
        };
        // An interactive shell ignores SIGTERM but not a hang-up.
        if interactive {
            group.signal(Sig::Hangup);
        }
        group.signal(Sig::Term);
        let entry = entry.clone();
        self.inner.runtime.spawn(async move {
            let mut done = entry.finished.subscribe();
            let ended = tokio::time::timeout(grace, done.wait_for(|f| *f))
                .await
                .is_ok();
            if !ended {
                group.kill();
            }
        });
    }

    pub async fn write_stdin(&self, id: &str, data: &[u8]) -> Result<()> {
        let entry = self.entry(id)?;
        if *entry.finished.borrow() {
            return Err(SupervisorError::NotRunning);
        }
        match &entry.input {
            Input::Pipe(stdin) => {
                let mut guard = stdin.lock().await;
                let Some(stdin) = guard.as_mut() else {
                    return Err(SupervisorError::Invalid("standard input is closed".into()));
                };
                stdin.write_all(data).await?;
                stdin.flush().await?;
                Ok(())
            }
            Input::Pty { writer, .. } => {
                let entry = entry.clone();
                let data = data.to_vec();
                tokio::task::spawn_blocking(move || {
                    let Input::Pty { writer, .. } = &entry.input else {
                        unreachable!()
                    };
                    let mut writer = writer.lock().unwrap();
                    writer.write_all(&data)?;
                    writer.flush()
                })
                .await
                .map_err(|e| SupervisorError::Io(e.to_string()))??;
                let _ = writer;
                Ok(())
            }
            Input::None => Err(SupervisorError::Unsupported(
                "this process cannot receive input".into(),
            )),
        }
    }

    /// Closes standard input (the process sees end of file).
    pub async fn close_stdin(&self, id: &str) -> Result<()> {
        let entry = self.entry(id)?;
        if let Input::Pipe(stdin) = &entry.input {
            stdin.lock().await.take();
        }
        Ok(())
    }

    pub fn resize(&self, id: &str, rows: u16, cols: u16) -> Result<()> {
        let entry = self.entry(id)?;
        match &entry.input {
            Input::Pty { master, .. } => master
                .lock()
                .unwrap()
                .resize(PtySize {
                    rows,
                    cols,
                    pixel_width: 0,
                    pixel_height: 0,
                })
                .map_err(|e| SupervisorError::Io(e.to_string())),
            _ => Err(SupervisorError::Unsupported(
                "only terminals can be resized".into(),
            )),
        }
    }

    /// Stops everything that is running, in reverse start order, and waits up
    /// to `deadline` for it to end; what is left is killed.
    pub async fn shutdown(&self, deadline: Duration) {
        let mut running: Vec<ProcessInfo> = self
            .list()
            .into_iter()
            .filter(|i| !i.state.is_terminal())
            .collect();
        running.sort_by_key(|i| std::cmp::Reverse(i.created_at));
        for info in &running {
            let _ = self.stop_within(&info.id, deadline / 2);
        }
        let waiting = futures_wait(self, &running);
        if tokio::time::timeout(deadline, waiting).await.is_err() {
            for info in &running {
                let _ = self.kill(&info.id);
            }
        }
    }

    fn start_sampler(&self) {
        let weak = Arc::downgrade(&self.inner);
        let interval = self.inner.config.sample_interval;
        tokio::spawn(async move {
            let mut system = sysinfo::System::new();
            loop {
                tokio::time::sleep(interval).await;
                let Some(inner) = weak.upgrade() else { return };
                crate::usage::sample(&inner, &mut system);
            }
        });
    }
}

async fn futures_wait(supervisor: &Supervisor, running: &[ProcessInfo]) {
    for info in running {
        let _ = supervisor.wait(&info.id).await;
    }
}

fn validate(request: &SpawnRequest) -> Result<()> {
    if request.command.trim().is_empty() || request.command.contains('\0') {
        return Err(SupervisorError::Invalid("a command is required".into()));
    }
    if request.args.iter().any(|a| a.contains('\0')) {
        return Err(SupervisorError::Invalid(
            "arguments cannot contain NUL".into(),
        ));
    }
    if let Some(cwd) = &request.cwd {
        if !cwd.is_dir() {
            return Err(SupervisorError::Invalid(format!(
                "the working directory {} does not exist",
                cwd.display()
            )));
        }
    }
    for (key, value) in &request.env {
        if key.is_empty() || key.contains('=') || key.contains('\0') || value.contains('\0') {
            return Err(SupervisorError::Invalid(format!(
                "bad environment variable {key:?}"
            )));
        }
    }
    Ok(())
}

/// The environment a process gets: only what is named, nothing else.
fn environment(request: &SpawnRequest) -> Vec<(String, String)> {
    let mut vars: Vec<(String, String)> = request
        .inherit
        .iter()
        .filter_map(|name| std::env::var(name).ok().map(|v| (name.clone(), v)))
        .collect();
    for (key, value) in &request.env {
        vars.retain(|(k, _)| k != key);
        vars.push((key.clone(), value.clone()));
    }
    vars
}

enum Source {
    Async(Box<dyn tokio::io::AsyncRead + Send + Unpin>),
    Blocking(Box<dyn Read + Send>),
}

struct Started {
    pid: u32,
    input: Input,
    readers: Vec<(Source, StreamKind)>,
    wait: Waiter,
}

enum Waiter {
    Pipes(Box<tokio::process::Child>),
    Pty(Box<dyn portable_pty::Child + Send + Sync>),
}

/// How a process ended.
struct Ended {
    code: Option<i32>,
    signal: Option<i32>,
}

fn start_pipes(request: &SpawnRequest) -> Result<Started> {
    let mut command = tokio::process::Command::new(&request.command);
    command
        .args(&request.args)
        .env_clear()
        .envs(environment(request))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(false);
    if let Some(cwd) = &request.cwd {
        command.current_dir(cwd);
    }
    #[cfg(unix)]
    command.process_group(0);
    #[cfg(windows)]
    {
        // CREATE_NO_WINDOW
        command.creation_flags(0x0800_0000);
    }
    let mut child = command
        .spawn()
        .map_err(|e| SupervisorError::Spawn(format!("{}: {e}", request.command)))?;
    let pid = child
        .id()
        .ok_or_else(|| SupervisorError::Spawn("the process ended at once".into()))?;
    let stdin = child.stdin.take();
    let stdout = child.stdout.take().expect("piped");
    let stderr = child.stderr.take().expect("piped");
    Ok(Started {
        pid,
        input: Input::Pipe(AsyncMutex::new(stdin)),
        readers: vec![
            (Source::Async(Box::new(stdout)), StreamKind::Stdout),
            (Source::Async(Box::new(stderr)), StreamKind::Stderr),
        ],
        wait: Waiter::Pipes(Box::new(child)),
    })
}

fn start_pty(request: &SpawnRequest, rows: u16, cols: u16) -> Result<Started> {
    let pair = native_pty_system()
        .openpty(PtySize {
            rows,
            cols,
            pixel_width: 0,
            pixel_height: 0,
        })
        .map_err(|e| SupervisorError::Spawn(e.to_string()))?;
    let mut command = CommandBuilder::new(&request.command);
    command.args(&request.args);
    command.env_clear();
    for (key, value) in environment(request) {
        command.env(key, value);
    }
    if !request.env.contains_key("TERM") {
        command.env("TERM", "xterm-256color");
    }
    if let Some(cwd) = &request.cwd {
        command.cwd(cwd);
    }
    // The child becomes a session leader, so its group is its own.
    let child = pair
        .slave
        .spawn_command(command)
        .map_err(|e| SupervisorError::Spawn(format!("{}: {e}", request.command)))?;
    drop(pair.slave);
    let pid = child
        .process_id()
        .ok_or_else(|| SupervisorError::Spawn("no process id".into()))?;
    let reader = pair
        .master
        .try_clone_reader()
        .map_err(|e| SupervisorError::Spawn(e.to_string()))?;
    let writer = pair
        .master
        .take_writer()
        .map_err(|e| SupervisorError::Spawn(e.to_string()))?;
    Ok(Started {
        pid,
        input: Input::Pty {
            writer: Mutex::new(writer),
            master: Mutex::new(pair.master),
        },
        readers: vec![(Source::Blocking(reader), StreamKind::Pty)],
        wait: Waiter::Pty(child),
    })
}

fn spawn_reader(
    source: Source,
    kind: StreamKind,
    entry: Arc<Entry>,
) -> tokio::task::JoinHandle<()> {
    match source {
        Source::Async(mut reader) => tokio::spawn(async move {
            let mut buffer = vec![0u8; MAX_CHUNK];
            loop {
                match reader.read(&mut buffer).await {
                    Ok(0) | Err(_) => break,
                    Ok(n) => record(&entry, kind, &buffer[..n]),
                }
            }
        }),
        Source::Blocking(mut reader) => tokio::task::spawn_blocking(move || {
            let mut buffer = vec![0u8; MAX_CHUNK];
            loop {
                match reader.read(&mut buffer) {
                    Ok(0) | Err(_) => break,
                    Ok(n) => record(&entry, kind, &buffer[..n]),
                }
            }
        }),
    }
}

fn record(entry: &Entry, kind: StreamKind, data: &[u8]) {
    entry.output.push(kind, data);
    if let Some(log) = &entry.log {
        // A failing log never stops the process.
        let _ = log.lock().unwrap().write_all(data);
    }
}

async fn monitor(
    supervisor: Supervisor,
    entry: Arc<Entry>,
    waiter: Waiter,
    readers: Vec<tokio::task::JoinHandle<()>>,
    reap_children: bool,
) {
    let ended = match waiter {
        Waiter::Pipes(mut child) => match child.wait().await {
            Ok(status) => Ended {
                code: status.code(),
                signal: signal_of(&status),
            },
            Err(_) => Ended {
                code: None,
                signal: None,
            },
        },
        Waiter::Pty(mut child) => tokio::task::spawn_blocking(move || match child.wait() {
            Ok(status) => Ended {
                code: Some(status.exit_code() as i32),
                signal: None,
            },
            Err(_) => Ended {
                code: None,
                signal: None,
            },
        })
        .await
        .unwrap_or(Ended {
            code: None,
            signal: None,
        }),
    };

    // The leader is gone. What is left in its group is ours to clean up, and
    // would otherwise hold the output pipes open.
    let group = *entry.group.lock().unwrap();
    if reap_children {
        if let Some(group) = group {
            group.kill();
        }
    }
    for reader in readers {
        // A grandchild that escaped the group may still hold a pipe.
        let _ = tokio::time::timeout(Duration::from_secs(2), reader).await;
    }

    let stop = entry.stop.load(Ordering::SeqCst);
    let (state, reason) = match (stop, &ended) {
        (STOP_REQUESTED, _) => (ProcessState::Cancelled, ExitReason::Requested),
        (STOP_TIMEOUT, _) => (ProcessState::Cancelled, ExitReason::TimedOut),
        (_, Ended { code: Some(_), .. }) => (ProcessState::Exited, ExitReason::Normal),
        (
            _,
            Ended {
                signal: Some(n), ..
            },
        ) => (ProcessState::Crashed, ExitReason::Signal { number: *n }),
        _ => (ProcessState::Crashed, ExitReason::Signal { number: 0 }),
    };
    if let Some(row) = entry.transition(state, |i| {
        i.exit_code = ended.code;
        i.exit_reason = Some(reason);
        i.exited_at = Some(now_millis());
        i.usage = None;
    }) {
        supervisor.publish(row);
    }
    let _ = entry.finished.send_replace(true);
}

#[cfg(unix)]
fn signal_of(status: &std::process::ExitStatus) -> Option<i32> {
    use std::os::unix::process::ExitStatusExt;
    status.signal()
}
#[cfg(not(unix))]
fn signal_of(_: &std::process::ExitStatus) -> Option<i32> {
    None
}

pub(crate) fn process_start_time(pid: u32) -> Option<f64> {
    let mut system = sysinfo::System::new();
    let pid = sysinfo::Pid::from_u32(pid);
    system.refresh_processes(sysinfo::ProcessesToUpdate::Some(&[pid]), true);
    system.process(pid).map(|p| p.start_time() as f64)
}

#[allow(dead_code)]
fn _assert_path(_: &Path) {}
