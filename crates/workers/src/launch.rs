//! Starting one worker process on a project's interpreter, and connecting to it.
//!
//! The worker is the runtime's native executable (`mlstudio-service --role X`), or, without one, `run_service.py
//! --role X` run by the app's Python, with a private socket and a random token (checked on every call). It prints a JSON "ready" line when it listens; a worker that
//! ends first is reported with its own last words.

use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use supervisor::{ProcessId, ProcessInfo, ProcessType, SpawnRequest, StreamKind, Supervisor};
use tonic::metadata::MetadataValue;
use tonic::service::Interceptor;
use tonic::transport::Channel;
use tonic::{Request, Status};
use ts_rs::TS;

use crate::error::{Result, WorkerError};

pub const TOKEN_HEADER: &str = "x-mlstudio-token";

/// Which services a worker process hosts (`--role` of runtime/run_service.py).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, TS)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum Role {
    Manager,
    Inspector,
    Datasets,
    Tables,
    Camera,
    Inference,
    /// Not a service: how a notebook's kernel, and a program that runs like a cell, is confined. Kernels are the host's own
    /// (`integrations/jupyter`); no worker of this role is started.
    Notebook,
    Tasks,
}

impl Role {
    pub fn name(self) -> &'static str {
        match self {
            Role::Manager => "manager",
            Role::Inspector => "inspector",
            Role::Datasets => "datasets",
            Role::Tables => "tables",
            Role::Camera => "camera",
            Role::Inference => "inference",
            Role::Notebook => "notebook",
            Role::Tasks => "tasks",
        }
    }
    pub fn process_type(self) -> ProcessType {
        match self {
            Role::Inference => ProcessType::Inference,
            Role::Notebook => ProcessType::Kernel,
            Role::Tasks => ProcessType::Training,
            _ => ProcessType::Python,
        }
    }
}

#[derive(Debug, Clone)]
pub struct WorkerSpec {
    pub role: Role,
    /// The project's id (for the process list) and folder.
    pub project_id: String,
    pub project_root: PathBuf,
    /// The project's interpreter: everything runs on it.
    pub python: PathBuf,
    /// The folder with `run_service.py` and the runtime's code (given by the app; never searched for).
    pub runtime_dir: PathBuf,
    /// The runtime built as a native executable. When set, it is what runs (`python` is not used); the runtime's
    /// folder is still given to it, because a project's own Python runs some of its scripts.
    pub executable: Option<PathBuf>,
    /// Shown in the process list, e.g. the model it serves.
    pub label: Option<String>,
    pub start_timeout: Duration,
    /// What the worker may do. `None` runs it with the user's own rights (tests, the manager). Its private work
    /// folder is made at launch, and its Python, the runtime and the folder of the socket are added to what it can
    /// read, so the policy names only what belongs to the project.
    pub sandbox: Option<sandbox::Policy>,
}

impl WorkerSpec {
    pub fn new(
        role: Role,
        project_id: &str,
        project_root: &Path,
        python: &Path,
        runtime_dir: &Path,
    ) -> Self {
        Self {
            role,
            project_id: project_id.into(),
            project_root: project_root.into(),
            python: python.into(),
            runtime_dir: runtime_dir.into(),
            executable: None,
            label: None,
            start_timeout: Duration::from_secs(60),
            sandbox: None,
        }
    }

    /// A worker that is the runtime's native executable.
    pub fn frozen(
        role: Role,
        project_id: &str,
        project_root: &Path,
        executable: &Path,
        runtime_dir: &Path,
    ) -> Self {
        let mut spec = Self::new(role, project_id, project_root, executable, runtime_dir);
        spec.executable = Some(executable.into());
        spec
    }
}

/// Adds the worker's token to every call.
#[derive(Clone)]
pub struct Auth(MetadataValue<tonic::metadata::Ascii>);

impl Interceptor for Auth {
    fn call(&mut self, mut request: Request<()>) -> std::result::Result<Request<()>, Status> {
        request.metadata_mut().insert(TOKEN_HEADER, self.0.clone());
        Ok(request)
    }
}

pub struct Worker {
    pub process_id: ProcessId,
    pub role: Role,
    channel: Channel,
    auth: Auth,
    supervisor: Supervisor,
    /// Holds the private folder of the socket; removed with the worker.
    _socket_dir: Option<tempfile::TempDir>,
    /// The sandbox it runs in: `confined (...)`, or why it is not.
    pub sandbox: String,
    pub confined: bool,
    /// Of the policy it was started with (empty without one): a changed policy needs a new process.
    pub policy_fingerprint: String,
}

impl Worker {
    /// A connection to the worker. Build a client with it: `XClient::with_interceptor(worker.channel(), worker.auth())`.
    pub fn channel(&self) -> Channel {
        self.channel.clone()
    }
    pub fn auth(&self) -> Auth {
        self.auth.clone()
    }
    pub fn info(&self) -> Option<ProcessInfo> {
        self.supervisor.get(&self.process_id).ok()
    }
    pub fn alive(&self) -> bool {
        self.info().is_some_and(|i| !i.state.is_terminal())
    }
    pub fn stop(&self) {
        let _ = self
            .supervisor
            .stop_within(&self.process_id, Duration::from_secs(3));
    }
}

#[derive(Deserialize)]
struct Ready {
    event: String,
    port: u16,
}

fn token() -> String {
    format!(
        "{}{}",
        uuid::Uuid::new_v4().simple(),
        uuid::Uuid::new_v4().simple()
    )
}

/// The folders a Python needs to be read: its environment and the installation under it (through `pyvenv.cfg`).
pub fn python_roots(python: &Path) -> Vec<PathBuf> {
    let mut roots = vec![];
    let mut add = |p: Option<PathBuf>| {
        if let Some(p) = p.and_then(|p| p.canonicalize().ok()) {
            if !roots.contains(&p) {
                roots.push(p);
            }
        }
    };
    add(python
        .parent()
        .and_then(Path::parent)
        .map(Path::to_path_buf));
    add(python
        .canonicalize()
        .ok()
        .and_then(|p| p.parent().and_then(Path::parent).map(Path::to_path_buf)));
    if let Some(config) = python
        .parent()
        .and_then(Path::parent)
        .map(|d| d.join("pyvenv.cfg"))
    {
        if let Ok(text) = std::fs::read_to_string(config) {
            for line in text.lines() {
                if let Some((key, value)) = line.split_once('=') {
                    if key.trim() == "home" && !value.trim().is_empty() {
                        add(Path::new(value.trim()).parent().map(Path::to_path_buf));
                    }
                }
            }
        }
    }
    roots
}

/// Starts the worker and returns once it is listening and connected (lazily: the first call dials).
pub async fn launch(supervisor: &Supervisor, spec: &WorkerSpec) -> Result<Worker> {
    let script = spec.runtime_dir.join("run_service.py");
    match &spec.executable {
        Some(exe) if !exe.is_file() => {
            return Err(WorkerError::Start(format!(
                "The runtime is missing: {} does not exist.",
                exe.display()
            )));
        }
        Some(_) => {}
        None => {
            if !spec.python.is_file() {
                return Err(WorkerError::Start(format!(
                    "The app's Python {} does not exist.",
                    spec.python.display()
                )));
            }
            if !script.is_file() {
                return Err(WorkerError::Start(format!(
                    "The runtime is missing: {} does not exist.",
                    script.display()
                )));
            }
        }
    }
    let token = token();
    let socket_dir = if cfg!(unix) {
        Some(tempfile::Builder::new().prefix("mlw").tempdir()?)
    } else {
        None
    };
    let socket = socket_dir.as_ref().map(|d| d.path().join("s.sock"));

    let mut args = match &spec.executable {
        // The executable is the program: it needs no interpreter and no script.
        Some(_) => vec!["--role".to_string(), spec.role.name().into()],
        None => vec![
            "-u".to_string(),
            script.display().to_string(),
            "--role".into(),
            spec.role.name().into(),
        ],
    };
    match &socket {
        Some(path) => args.extend(["--socket".into(), path.display().to_string()]),
        None => args.push("--tcp".into()),
    }
    // Inside the project's sandbox the worker can only reach what the policy names, plus what it needs to run.
    let mut program = spec
        .executable
        .as_deref()
        .unwrap_or(&spec.python)
        .display()
        .to_string();
    let mut confined = false;
    let mut note = "not confined: no sandbox policy".to_string();
    let mut fingerprint = String::new();
    if let Some(policy) = &spec.sandbox {
        fingerprint = policy.fingerprint();
        if let Some(dir) = &socket_dir {
            let mut policy = policy.clone();
            policy.work = dir.path().to_path_buf();
            policy.local_sockets = true;
            match &spec.executable {
                // The executable and the folder of its libraries beside it.
                Some(exe) => {
                    if let Some(dir) = exe.parent().and_then(|d| d.canonicalize().ok()) {
                        policy.readable.push(dir);
                    }
                }
                None => policy.readable.extend(python_roots(&spec.python)),
            }
            policy.readable.push(spec.runtime_dir.clone());
            let wrapped = sandbox::wrap(&program, &args, &policy);
            (program, args, confined, note) = (
                wrapped.program,
                wrapped.args,
                wrapped.confined,
                wrapped.note,
            );
        } else {
            note = "not confined: this system has no private socket folder for it".into();
        }
    }
    let mut request = SpawnRequest::new(spec.role.process_type(), program)
        .args(args)
        .cwd(&spec.project_root)
        .env("MLSTUDIO_TOKEN", &token)
        .env("PYTHONPATH", spec.runtime_dir.display().to_string())
        // For the built runtime, which cannot find its source folder by where its code is.
        .env("MLSTUDIO_RUNTIME", spec.runtime_dir.display().to_string())
        .env("PYTHONNOUSERSITE", "1")
        // The runtime is the app's code: nothing is written into it.
        .env("PYTHONDONTWRITEBYTECODE", "1");
    if confined {
        // Its children (a kernel, a training) cannot be confined again, so they inherit this sandbox.
        request = request.env(sandbox::ENV_MARKER, "1");
        if let Some(dir) = &socket_dir {
            request = request.env("TMPDIR", dir.path().display().to_string());
        }
    }
    request.project_id = Some(spec.project_id.clone());
    request.environment_profile = Some(format!("worker:{}", spec.role.name()));
    request.grace = Duration::from_secs(3);
    request.reap_children = true;
    let id = supervisor.spawn(request).await?;

    let port = match wait_ready(supervisor, &id, spec.start_timeout).await {
        Ok(port) => port,
        Err(error) => {
            let _ = supervisor.kill(&id);
            return Err(error);
        }
    };
    let channel = connect(socket.as_deref(), port)?;
    let value =
        MetadataValue::try_from(token.as_str()).map_err(|e| WorkerError::Connect(e.to_string()))?;
    Ok(Worker {
        process_id: id,
        role: spec.role,
        channel,
        auth: Auth(value),
        supervisor: supervisor.clone(),
        _socket_dir: socket_dir,
        sandbox: note,
        confined,
        policy_fingerprint: fingerprint,
    })
}

async fn wait_ready(supervisor: &Supervisor, id: &str, limit: Duration) -> Result<u16> {
    let (replay, mut live) = supervisor.subscribe(id)?;
    let mut text = String::new();
    let mut last = None;
    let mut port = None;
    let mut feed = |chunk: &supervisor::Chunk, text: &mut String| {
        if last.is_some_and(|l| chunk.seq <= l) || chunk.stream == StreamKind::Stderr {
            return None;
        }
        last = Some(chunk.seq);
        text.push_str(&String::from_utf8_lossy(&chunk.data));
        text.lines()
            .filter_map(|l| serde_json::from_str::<Ready>(l.trim()).ok())
            .find(|r| r.event == "ready")
            .map(|r| r.port)
    };
    for chunk in &replay {
        port = port.or(feed(chunk, &mut text));
    }
    if let Some(port) = port {
        return Ok(port);
    }
    let waiter = {
        let supervisor = supervisor.clone();
        let id = id.to_string();
        tokio::spawn(async move { supervisor.wait(&id).await })
    };
    tokio::pin!(waiter);
    let deadline = tokio::time::sleep(limit);
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            chunk = live.recv() => {
                if let Ok(chunk) = chunk {
                    if let Some(port) = feed(&chunk, &mut text) {
                        return Ok(port);
                    }
                }
            }
            _ = &mut waiter => {
                // It ended before it was ready: say why, in its own words.
                return Err(WorkerError::Start(format!("it exited before it was ready: {}", last_words(supervisor, id))));
            }
            _ = &mut deadline => {
                return Err(WorkerError::Start(format!("it was not ready within {}s", limit.as_secs())));
            }
        }
    }
}

fn last_words(supervisor: &Supervisor, id: &str) -> String {
    let Ok((replay, _)) = supervisor.subscribe(id) else {
        return "no reason given".into();
    };
    let all: String = replay
        .iter()
        .flat_map(|c| {
            String::from_utf8_lossy(&c.data)
                .into_owned()
                .chars()
                .collect::<Vec<_>>()
        })
        .collect();
    all.lines()
        .rev()
        .map(str::trim)
        .find(|l| !l.is_empty() && !l.starts_with('{'))
        .or_else(|| all.lines().rev().map(str::trim).find(|l| !l.is_empty()))
        .map(|l| {
            // The worker logs JSON; its message is the useful part.
            serde_json::from_str::<serde_json::Value>(l)
                .ok()
                .and_then(|v| v.get("message").and_then(|m| m.as_str()).map(String::from))
                .unwrap_or_else(|| l.to_string())
        })
        .unwrap_or_else(|| "no reason given".into())
}

/// A lazy connection to a worker listening on a Unix socket.
#[cfg(unix)]
pub fn connect_socket(path: &Path) -> Result<Channel> {
    connect(Some(path), 0)
}

#[cfg(unix)]
fn connect(socket: Option<&Path>, port: u16) -> Result<Channel> {
    let _ = port;
    let path = socket.expect("a socket on unix").to_path_buf();
    let connector = tower::service_fn(move |_: tonic::transport::Uri| {
        let path = path.clone();
        async move {
            Ok::<_, std::io::Error>(hyper_util::rt::TokioIo::new(
                tokio::net::UnixStream::connect(path).await?,
            ))
        }
    });
    // The address is ignored: the connector dials the socket.
    Ok(tonic::transport::Endpoint::try_from("http://worker.local")
        .map_err(|e| WorkerError::Connect(e.to_string()))?
        .connect_with_connector_lazy(connector))
}

#[cfg(not(unix))]
fn connect(_socket: Option<&Path>, port: u16) -> Result<Channel> {
    Ok(Channel::from_shared(format!("http://127.0.0.1:{port}"))
        .map_err(|e| WorkerError::Connect(e.to_string()))?
        .connect_lazy())
}
