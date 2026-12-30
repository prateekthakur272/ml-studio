//! One kernel: an `ipykernel` process (started and watched by the supervisor, confined by the sandbox) and the sockets to
//! it. It runs one cell at a time.

use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex as StdMutex;
use std::time::Duration;

use sandbox::Policy;
use serde::Serialize;
use serde_json::{json, Value};
use supervisor::{ProcessType, SpawnRequest, Supervisor};
use tokio::sync::Mutex;
use zeromq::{DealerSocket, Socket, SocketRecv, SocketSend, SubSocket};

use crate::error::{Error, ErrorKind, Result};
use crate::{events, wire};

/// How long a kernel has to answer after it starts.
pub const STARTUP: Duration = Duration::from_secs(60);
/// Output of one run beyond this is dropped (the run says so once).
pub const MAX_OUTPUT_BYTES: usize = 8 * 1024 * 1024;
pub const MAX_CODE_BYTES: usize = 4 * 1024 * 1024;
const POLL: Duration = Duration::from_millis(250);
/// The environment names a caller may add: the app's own, never a way to change the kernel's system.
pub const ENV_PREFIX: &str = "MLSTUDIO_";

/// How to start a kernel.
#[derive(Debug, Clone)]
pub struct Launch {
    /// The Python that runs it; it needs the `ipykernel` package.
    pub python: PathBuf,
    /// The kernel's working folder.
    pub working_dir: PathBuf,
    /// Extra environment, names starting with `MLSTUDIO_`.
    pub env: BTreeMap<String, String>,
    /// What the kernel may read, change and reach. The kernel's own private folder is added to it.
    pub policy: Policy,
    /// The project it belongs to, for the process list.
    pub project_id: Option<String>,
}

/// What a person is told about a kernel.
#[derive(Debug, Clone, Default, Serialize, PartialEq, Eq)]
pub struct KernelInfo {
    /// none, starting, idle, busy or dead.
    pub state: String,
    pub python: String,
    pub python_version: String,
    /// Why the kernel is dead or could not start, when it is.
    pub problem: String,
    /// "confined", "confined, network allowed", or "none: " and the reason.
    pub sandbox: String,
}

struct Live {
    folder: PathBuf,
    shell: DealerSocket,
    iopub: SubSocket,
    key: Vec<u8>,
    session: String,
}

pub struct Kernel {
    supervisor: Supervisor,
    info: StdMutex<KernelInfo>,
    process: StdMutex<Option<String>>,
    launch: StdMutex<Option<Launch>>,
    /// Held for the whole of a cell.
    live: Mutex<Option<Live>>,
    /// One start, stop or restart at a time.
    lifecycle: Mutex<()>,
    /// The cell whose caller went away: the kernel is still finishing it, and the next cell waits for that.
    abandoned: StdMutex<Option<String>>,
}

fn state(info: &StdMutex<KernelInfo>, state: &str, problem: &str) {
    let mut info = info.lock().unwrap();
    info.state = state.into();
    info.problem = problem.into();
}

/// A kernel gets a small environment, not the whole of ours: a user's tokens and keys must not reach code that was not
/// written for them. Its home and caches are in its own folder, so nothing is written elsewhere.
pub fn kernel_environment(
    python: &Path,
    home: &Path,
    extra: &BTreeMap<String, String>,
) -> BTreeMap<String, String> {
    let mut path = vec![python
        .parent()
        .map(|p| p.display().to_string())
        .unwrap_or_default()];
    path.extend(["/usr/bin", "/bin", "/usr/sbin", "/sbin"].map(String::from));
    let join = |p: &str| home.join(p).display().to_string();
    let mut env: BTreeMap<String, String> = [
        ("PATH", path.join(if cfg!(windows) { ";" } else { ":" })),
        (
            "LANG",
            std::env::var("LANG").unwrap_or_else(|_| "en_US.UTF-8".into()),
        ),
        ("HOME", home.display().to_string()),
        ("TMPDIR", home.display().to_string()),
        ("IPYTHONDIR", join("ipython")),
        ("JUPYTER_RUNTIME_DIR", join("runtime")),
        ("MPLCONFIGDIR", join("matplotlib")),
        ("XDG_CACHE_HOME", join("cache")),
        ("XDG_CONFIG_HOME", join("config")),
        ("XDG_DATA_HOME", join("data")),
        ("PYTHONDONTWRITEBYTECODE", "1".into()),
    ]
    .into_iter()
    .map(|(k, v)| (k.to_string(), v))
    .collect();
    for name in ["TZ", "SYSTEMROOT", "LC_ALL", "LC_CTYPE"] {
        if let Ok(value) = std::env::var(name) {
            env.insert(name.into(), value);
        }
    }
    env.extend(extra.clone());
    env
}

/// Refuses an environment that is not the app's own names.
pub fn check_env(env: &BTreeMap<String, String>) -> Result<()> {
    match env.keys().find(|k| !k.starts_with(ENV_PREFIX)) {
        Some(bad) => Err(Error::invalid(format!(
            "A kernel's extra environment is names starting with {ENV_PREFIX}: \"{bad}\" is not."
        ))),
        None => Ok(()),
    }
}

/// The version of a Python that can run a kernel.
pub async fn check_python(python: &Path) -> Result<String> {
    if !python.is_absolute() || !python.is_file() {
        return Err(Error::invalid(
            "Choose a Python for this notebook, or create an environment for notebooks.",
        ));
    }
    let run = tokio::process::Command::new(python)
        .args([
            "-I",
            "-c",
            "import ipykernel, sys; print(sys.version.split()[0])",
        ])
        .kill_on_drop(true)
        .output();
    let done = tokio::time::timeout(Duration::from_secs(30), run)
        .await
        .map_err(|_| Error::invalid("That Python did not answer in time."))?
        .map_err(|e| Error::invalid(format!("That Python could not be run: {e}")))?;
    if !done.status.success() {
        return Err(Error::new(
            ErrorKind::DependencyMissing,
            "The package ipykernel is not installed in that Python. Install it there, or create an environment for notebooks.",
        ));
    }
    Ok(String::from_utf8_lossy(&done.stdout).trim().to_string())
}

/// A short, private folder: Unix socket paths are limited to about 100 characters.
fn private_folder() -> Result<PathBuf> {
    let folder = std::env::temp_dir().join(format!("mlk{}", &wire::new_id()[..10]));
    let made = {
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            std::fs::DirBuilder::new().mode(0o700).create(&folder)
        }
        #[cfg(not(unix))]
        {
            std::fs::create_dir(&folder)
        }
    };
    made.map_err(|e| {
        Error::kernel(format!(
            "A private folder for the kernel could not be made: {e}"
        ))
    })?;
    folder.canonicalize().map_err(|e| {
        Error::kernel(format!(
            "A private folder for the kernel could not be made: {e}"
        ))
    })
}

struct Ports {
    /// `connection.ip` and what the endpoints are made of.
    transport: &'static str,
    ip: String,
    shell: u16,
    iopub: u16,
    control: u16,
    stdin: u16,
    hb: u16,
}

impl Ports {
    fn new(folder: &Path) -> Result<Self> {
        #[cfg(unix)]
        {
            Ok(Self {
                transport: "ipc",
                ip: folder.join("k").display().to_string(),
                control: 1,
                shell: 2,
                iopub: 3,
                stdin: 4,
                hb: 5,
            })
        }
        #[cfg(not(unix))]
        {
            let free = || -> Result<u16> {
                std::net::TcpListener::bind("127.0.0.1:0")
                    .and_then(|l| l.local_addr())
                    .map(|a| a.port())
                    .map_err(|e| Error::kernel(format!("No free port: {e}")))
            };
            let _ = folder;
            Ok(Self {
                transport: "tcp",
                ip: "127.0.0.1".into(),
                control: free()?,
                shell: free()?,
                iopub: free()?,
                stdin: free()?,
                hb: free()?,
            })
        }
    }

    fn endpoint(&self, port: u16) -> String {
        if self.transport == "ipc" {
            format!("ipc://{}-{port}", self.ip)
        } else {
            format!("tcp://{}:{port}", self.ip)
        }
    }

    fn file(&self, key: &str) -> Value {
        json!({
            "transport": self.transport,
            "ip": self.ip,
            "control_port": self.control,
            "shell_port": self.shell,
            "iopub_port": self.iopub,
            "stdin_port": self.stdin,
            "hb_port": self.hb,
            "signature_scheme": "hmac-sha256",
            "key": key,
            "kernel_name": "python3",
        })
    }
}

/// Stops an interrupted cell if its future is dropped before the cell ended (the caller went away).
struct Running<'a> {
    kernel: &'a Kernel,
    id: String,
    done: bool,
}

impl Drop for Running<'_> {
    fn drop(&mut self) {
        if !self.done {
            self.kernel.interrupt();
            *self.kernel.abandoned.lock().unwrap() = Some(self.id.clone());
        }
        let mut info = self.kernel.info.lock().unwrap();
        if info.state == "busy" {
            info.state = "idle".into();
        }
    }
}

impl Kernel {
    pub fn new(supervisor: Supervisor) -> Self {
        Self {
            supervisor,
            info: StdMutex::new(KernelInfo {
                state: "none".into(),
                ..KernelInfo::default()
            }),
            process: StdMutex::new(None),
            launch: StdMutex::new(None),
            live: Mutex::new(None),
            lifecycle: Mutex::new(()),
            abandoned: StdMutex::new(None),
        }
    }

    fn alive(&self) -> bool {
        let id = self.process.lock().unwrap().clone();
        id.and_then(|id| self.supervisor.get(&id).ok())
            .is_some_and(|info| !info.state.is_terminal())
    }

    /// The kernel as it is now (a kernel that was running and is not any more is `dead`).
    pub fn info(&self) -> KernelInfo {
        let running = matches!(self.info.lock().unwrap().state.as_str(), "idle" | "busy");
        if running && !self.alive() {
            state(&self.info, "dead", "The kernel stopped unexpectedly.");
        }
        self.info.lock().unwrap().clone()
    }

    /// Starts the kernel unless it is running.
    pub async fn start(&self, launch: Launch) -> Result<()> {
        let _only = self.lifecycle.lock().await;
        if self.alive() {
            return Ok(());
        }
        self.start_locked(launch).await
    }

    async fn start_locked(&self, launch: Launch) -> Result<()> {
        check_env(&launch.env)?;
        self.teardown().await;
        let version = check_python(&launch.python).await?;
        {
            let mut info = self.info.lock().unwrap();
            info.python = launch.python.display().to_string();
            info.python_version = version;
            info.sandbox = String::new();
        }
        state(&self.info, "starting", "");
        *self.launch.lock().unwrap() = Some(launch.clone());
        match self.launch_kernel(&launch).await {
            Ok(live) => {
                *self.live.lock().await = Some(live);
                state(&self.info, "idle", "");
                Ok(())
            }
            Err(error) => {
                self.teardown().await;
                let problem = format!(
                    "The kernel did not start: {}",
                    truncate(&error.message, 300)
                );
                state(&self.info, "dead", &problem);
                Err(Error::kernel(problem))
            }
        }
    }

    async fn launch_kernel(&self, launch: &Launch) -> Result<Live> {
        let folder = private_folder()?;
        let session = wire::new_id();
        let key = wire::new_id();
        let ports = Ports::new(&folder)?;
        let connection = folder.join("k.json");
        std::fs::write(&connection, ports.file(&key).to_string())
            .map_err(|e| Error::kernel(format!("The connection file could not be written: {e}")))?;
        let python = launch.python.display().to_string();
        let args: Vec<String> = [
            "-m",
            "ipykernel_launcher",
            "-f",
            &connection.display().to_string(),
        ]
        .map(String::from)
        .into();
        let mut policy = launch.policy.clone();
        policy.work = folder.clone();
        policy.local_sockets = true;
        policy.services = true;
        policy.readable.push(folder.clone());
        policy.writable.push(folder.clone());
        let cwd = if launch.working_dir.is_dir() {
            policy.readable.push(launch.working_dir.clone());
            Some(launch.working_dir.clone())
        } else {
            None
        };
        let wrapped = sandbox::wrap(&python, &args, &policy);
        self.info.lock().unwrap().sandbox = if wrapped.confined {
            if policy.network {
                "confined, network allowed".into()
            } else {
                "confined".into()
            }
        } else {
            format!("none: {}", wrapped.note)
        };
        let mut env = kernel_environment(&launch.python, &folder, &launch.env);
        if wrapped.confined {
            env.insert(sandbox::ENV_MARKER.into(), "1".into());
        }
        let mut request =
            SpawnRequest::new(ProcessType::Kernel, wrapped.program).args(wrapped.args);
        request.cwd = cwd;
        request.env = env;
        request.inherit = vec![];
        request.project_id = launch.project_id.clone();
        request.grace = Duration::from_secs(3);
        let id = self
            .supervisor
            .spawn(request)
            .await
            .map_err(|e| Error::kernel(e.to_string()))?;
        *self.process.lock().unwrap() = Some(id.clone());
        let mut live = self
            .connect(&id, &folder, &ports, key.into_bytes(), session)
            .await?;
        self.ready(&id, &mut live).await?;
        Ok(live)
    }

    /// The sockets, once the kernel has bound them.
    async fn connect(
        &self,
        process: &str,
        folder: &Path,
        ports: &Ports,
        key: Vec<u8>,
        session: String,
    ) -> Result<Live> {
        let deadline = tokio::time::Instant::now() + STARTUP;
        if ports.transport == "ipc" {
            let last = PathBuf::from(format!("{}-{}", ports.ip, ports.iopub));
            while !last.exists() {
                self.still_starting(process, deadline)?;
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        }
        let mut shell = DealerSocket::new();
        let mut iopub = SubSocket::new();
        loop {
            self.still_starting(process, deadline)?;
            let tried = async {
                shell.connect(&ports.endpoint(ports.shell)).await?;
                iopub.connect(&ports.endpoint(ports.iopub)).await?;
                iopub.subscribe("").await
            }
            .await;
            match tried {
                Ok(()) => break,
                Err(_) => {
                    shell = DealerSocket::new();
                    iopub = SubSocket::new();
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
            }
        }
        Ok(Live {
            folder: folder.to_path_buf(),
            shell,
            iopub,
            key,
            session,
        })
    }

    fn still_starting(&self, process: &str, deadline: tokio::time::Instant) -> Result<()> {
        if tokio::time::Instant::now() > deadline {
            return Err(Error::kernel("it did not answer in time"));
        }
        let gone = self
            .supervisor
            .get(process)
            .map(|i| i.state.is_terminal())
            .unwrap_or(true);
        if gone {
            return Err(Error::kernel(format!(
                "it stopped while starting{}",
                self.last_output(process)
            )));
        }
        Ok(())
    }

    /// The end of what the kernel printed, to say why it stopped.
    fn last_output(&self, process: &str) -> String {
        let Ok((chunks, _)) = self.supervisor.subscribe(process) else {
            return String::new();
        };
        let text: String = chunks
            .iter()
            .map(|c| String::from_utf8_lossy(&c.data).to_string())
            .collect();
        let text = text.trim();
        if text.is_empty() {
            String::new()
        } else {
            let tail: String = text
                .chars()
                .rev()
                .take(300)
                .collect::<Vec<_>>()
                .into_iter()
                .rev()
                .collect();
            format!(": {tail}")
        }
    }

    /// Waits until the kernel answers and its output channel is connected: asks who it is until both a reply on the shell
    /// channel and a status message on the output channel (which proves the subscription is in place) have come.
    async fn ready(&self, process: &str, live: &mut Live) -> Result<()> {
        let deadline = tokio::time::Instant::now() + STARTUP;
        let mut asked: HashSet<String> = HashSet::new();
        let (mut replied, mut subscribed) = (false, false);
        while !(replied && subscribed) {
            self.still_starting(process, deadline)?;
            let (id, message) =
                wire::encode(&live.key, &live.session, "kernel_info_request", &json!({}));
            asked.insert(id);
            let _ = live.shell.send(message).await;
            for _ in 0..4 {
                if let Ok(Ok(m)) =
                    tokio::time::timeout(Duration::from_millis(60), live.shell.recv()).await
                {
                    if let Some(got) = wire::decode(&live.key, &m) {
                        replied |=
                            got.msg_type == "kernel_info_reply" && asked.contains(&got.parent_id);
                    }
                }
                if let Ok(Ok(m)) =
                    tokio::time::timeout(Duration::from_millis(60), live.iopub.recv()).await
                {
                    if let Some(got) = wire::decode(&live.key, &m) {
                        subscribed |= got.msg_type == "status" && asked.contains(&got.parent_id);
                    }
                }
            }
        }
        Ok(())
    }

    /// Ends the kernel's process and drops the connection and its private folder.
    async fn teardown(&self) {
        let id = self.process.lock().unwrap().take();
        if let Some(id) = id {
            let _ = self.supervisor.stop_within(&id, Duration::from_secs(2));
            let _ = tokio::time::timeout(Duration::from_secs(8), self.supervisor.wait(&id)).await;
        }
        // A cell that is running ends now that the process is gone.
        if let Some(live) = self.live.lock().await.take() {
            let folder = live.folder.clone();
            drop(live);
            let _ = std::fs::remove_dir_all(folder);
        }
    }

    pub async fn stop(&self) {
        let _only = self.lifecycle.lock().await;
        self.teardown().await;
        state(&self.info, "none", "");
    }

    /// A fresh kernel: with `launch`, or the same way as the last one.
    pub async fn restart(&self, launch: Option<Launch>) -> Result<()> {
        let _only = self.lifecycle.lock().await;
        let launch = launch.or_else(|| self.launch.lock().unwrap().clone());
        match launch {
            Some(launch) => self.start_locked(launch).await,
            None => Ok(()),
        }
    }

    /// Asks what the kernel is running to stop (a keyboard interrupt); the kernel stays.
    pub fn interrupt(&self) {
        if let Some(id) = self.process.lock().unwrap().clone() {
            let _ = self.supervisor.interrupt(&id);
        }
    }

    /// Runs `code` and reports its events to `sink`, ending with a `done`. If `sink` says no (nobody is listening) the cell is
    /// interrupted; if this future is dropped the cell is too. One cell at a time.
    pub async fn execute(&self, code: &str, mut sink: impl FnMut(Value) -> bool) -> Result<()> {
        if code.len() > MAX_CODE_BYTES {
            return Err(Error::invalid("That cell is too large to run."));
        }
        let mut guard = match self.live.try_lock() {
            Ok(guard) => guard,
            Err(_) => {
                return Err(Error::new(
                    ErrorKind::Busy,
                    "This notebook is already running a cell.",
                ))
            }
        };
        let Some(live) = guard.as_mut().filter(|_| self.alive()) else {
            state(&self.info, "dead", "The kernel is not running.");
            sink(json!({"type": "done", "status": "dead", "execution_count": Value::Null}));
            return Ok(());
        };
        // A cell that was left going (its caller went away) is finished first, or the kernel would run this one into it.
        let old = self.abandoned.lock().unwrap().take();
        if let Some(old) = old {
            let deadline = tokio::time::Instant::now() + Duration::from_secs(30);
            while tokio::time::Instant::now() < deadline && self.alive() {
                if let Ok(Ok(m)) = tokio::time::timeout(POLL, live.iopub.recv()).await {
                    if let Some(got) = wire::decode(&live.key, &m) {
                        if got.parent_id == old
                            && got.msg_type == "status"
                            && got.content.get("execution_state").and_then(Value::as_str)
                                == Some("idle")
                        {
                            break;
                        }
                    }
                }
            }
        }
        let content = json!({
            "code": code, "silent": false, "store_history": true,
            "user_expressions": {}, "allow_stdin": false, "stop_on_error": false,
        });
        let (message_id, request) =
            wire::encode(&live.key, &live.session, "execute_request", &content);
        let mut running = Running {
            kernel: self,
            id: message_id.clone(),
            done: false,
        };
        live.shell
            .send(request)
            .await
            .map_err(|e| Error::kernel(format!("The cell could not be sent: {e}")))?;
        state(&self.info, "busy", "");
        let (mut sent, mut dropped, mut count) = (0usize, false, Value::Null);
        let (mut failed, mut stopped, mut interrupted) = (false, false, false);
        loop {
            let got = match tokio::time::timeout(POLL, live.iopub.recv()).await {
                Err(_) => {
                    if !self.alive() {
                        state(&self.info, "dead", "The kernel stopped unexpectedly.");
                        sink(json!({"type": "done", "status": "dead", "execution_count": count}));
                        running.done = true;
                        return Ok(());
                    }
                    continue;
                }
                Ok(Err(_)) => {
                    state(&self.info, "dead", "The kernel stopped unexpectedly.");
                    sink(json!({"type": "done", "status": "dead", "execution_count": count}));
                    running.done = true;
                    return Ok(());
                }
                Ok(Ok(message)) => message,
            };
            // Shell replies are not read here: only what the kernel publishes about this cell.
            let Some(message) = wire::decode(&live.key, &got) else {
                continue;
            };
            if message.parent_id != message_id {
                continue;
            }
            if message.msg_type == "status" {
                if message
                    .content
                    .get("execution_state")
                    .and_then(Value::as_str)
                    == Some("idle")
                {
                    break;
                }
                continue;
            }
            let Some(event) = events::event(&message.msg_type, &message.content) else {
                continue;
            };
            match event["type"].as_str() {
                Some("input") => count = event["execution_count"].clone(),
                Some("error") => {
                    failed = true;
                    stopped = stopped || event["ename"] == "KeyboardInterrupt";
                }
                _ => {}
            }
            sent += event.to_string().len();
            if sent > MAX_OUTPUT_BYTES {
                if !dropped {
                    dropped = true;
                    if !sink(json!({"type": "truncated"})) && !interrupted {
                        interrupted = true;
                        self.interrupt();
                    }
                }
                continue;
            }
            if !sink(event) && !interrupted {
                interrupted = true;
                self.interrupt();
            }
        }
        let status = if stopped {
            "aborted"
        } else if failed {
            "error"
        } else {
            "ok"
        };
        sink(json!({"type": "done", "status": status, "execution_count": count}));
        running.done = true;
        Ok(())
    }
}

fn truncate(text: &str, max: usize) -> String {
    text.chars().take(max).collect()
}
