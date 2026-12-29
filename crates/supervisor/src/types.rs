//! What the registry knows about a process, and what may be asked of the
//! supervisor. Everything here crosses into the UI, so it is `Serialize + TS`.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use ts_rs::TS;

pub type ProcessId = String;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq, Hash)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
#[ts(export)]
pub enum ProcessState {
    Created,
    Queued,
    Starting,
    Running,
    Stopping,
    /// Ended by itself; the exit code says how it went.
    Exited,
    /// Could not be started.
    Failed,
    /// Ended because it was asked to stop (or its timeout passed).
    Cancelled,
    /// Ended without being asked and without an exit code: killed by a signal,
    /// or the application died while it ran.
    Crashed,
    /// Found after a restart and its fate could not be determined.
    Unknown,
}

impl ProcessState {
    pub fn is_terminal(self) -> bool {
        matches!(
            self,
            Self::Exited | Self::Failed | Self::Cancelled | Self::Crashed | Self::Unknown
        )
    }

    /// The only moves the registry accepts. Anything else is a bug and is
    /// refused (and logged), never applied.
    pub fn can_become(self, next: Self) -> bool {
        use ProcessState::*;
        matches!(
            (self, next),
            (Created, Queued)
                | (Created, Starting)
                | (Queued, Starting)
                | (Queued, Cancelled)
                | (Starting, Running)
                | (Starting, Failed)
                | (Starting, Stopping)
                | (Running, Stopping)
                | (Running, Exited)
                | (Running, Crashed)
                | (Running, Cancelled)
                | (Stopping, Cancelled)
                | (Stopping, Exited)
                | (Stopping, Crashed)
                // after a restart
                | (Running, Unknown)
                | (Starting, Unknown)
                | (Stopping, Unknown)
                | (Unknown, Stopping)
                | (Unknown, Crashed)
                | (Unknown, Cancelled)
        )
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum ProcessType {
    Python,
    Kernel,
    Training,
    Evaluation,
    Inference,
    Shell,
    Git,
    Uv,
    Conda,
    Docker,
    Cli,
    Remote,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum Backend {
    Local,
    Docker,
    Ssh,
}

/// Why a process ended, when that is known.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "snake_case")]
#[ts(export)]
pub enum ExitReason {
    Normal,
    Requested,
    TimedOut,
    Signal { number: i32 },
    HostRestarted,
    StartFailed { message: String },
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Default)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ResourceUsage {
    /// Percent of one core, summed over the process and its children.
    pub cpu_percent: f32,
    pub memory_bytes: f64,
    pub process_count: u32,
}

/// One row of the registry.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ProcessInfo {
    pub id: ProcessId,
    pub parent_id: Option<ProcessId>,
    pub pid: Option<u32>,
    /// The OS start time of `pid` (seconds since the epoch): tells our process
    /// from a later one that reused the number.
    pub pid_started_at: Option<f64>,
    pub process_type: ProcessType,
    pub command: String,
    pub args: Vec<String>,
    pub working_directory: Option<String>,
    pub environment_profile: Option<String>,
    pub owner_project_id: Option<String>,
    pub owner_job_id: Option<String>,
    pub backend: Backend,
    pub state: ProcessState,
    pub exit_code: Option<i32>,
    pub exit_reason: Option<ExitReason>,
    #[ts(type = "number")]
    pub created_at: i64,
    #[ts(type = "number | null")]
    pub started_at: Option<i64>,
    #[ts(type = "number | null")]
    pub exited_at: Option<i64>,
    pub interactive: bool,
    pub log_path: Option<String>,
    pub usage: Option<ResourceUsage>,
    /// Output the buffer had to drop (it keeps the newest).
    #[ts(type = "number")]
    pub dropped_bytes: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Io {
    /// stdout/stderr through pipes.
    Pipes,
    /// A pseudo-terminal of this size (interactive shells).
    Pty { rows: u16, cols: u16 },
}

/// A request to start a process. The command and arguments are separate
/// values: nothing here is ever joined into a shell string.
#[derive(Debug, Clone)]
pub struct SpawnRequest {
    pub process_type: ProcessType,
    pub command: String,
    pub args: Vec<String>,
    pub cwd: Option<PathBuf>,
    /// Added to the (scrubbed) environment.
    pub env: BTreeMap<String, String>,
    /// Names copied from the host's environment. Everything else is withheld.
    pub inherit: Vec<String>,
    pub environment_profile: Option<String>,
    pub project_id: Option<String>,
    pub job_id: Option<String>,
    pub parent_id: Option<ProcessId>,
    pub io: Io,
    /// Stopped (and marked cancelled/timed out) after this long.
    pub timeout: Option<Duration>,
    /// How long a requested stop waits before the whole group is killed.
    pub grace: Duration,
    /// Kill what is left in the process group when the process exits.
    pub reap_children: bool,
    /// Where output is also written (append), if anywhere.
    pub log_path: Option<PathBuf>,
}

impl SpawnRequest {
    pub fn new(process_type: ProcessType, command: impl Into<String>) -> Self {
        Self {
            process_type,
            command: command.into(),
            args: vec![],
            cwd: None,
            env: BTreeMap::new(),
            inherit: DEFAULT_INHERIT.iter().map(|s| s.to_string()).collect(),
            environment_profile: None,
            project_id: None,
            job_id: None,
            parent_id: None,
            io: Io::Pipes,
            timeout: None,
            grace: Duration::from_secs(5),
            reap_children: true,
            log_path: None,
        }
    }
    pub fn args<I: IntoIterator<Item = S>, S: Into<String>>(mut self, args: I) -> Self {
        self.args = args.into_iter().map(Into::into).collect();
        self
    }
    pub fn cwd(mut self, cwd: impl Into<PathBuf>) -> Self {
        self.cwd = Some(cwd.into());
        self
    }
    pub fn env(mut self, key: impl Into<String>, value: impl Into<String>) -> Self {
        self.env.insert(key.into(), value.into());
        self
    }
    pub fn io(mut self, io: Io) -> Self {
        self.io = io;
        self
    }
    pub fn timeout(mut self, timeout: Duration) -> Self {
        self.timeout = Some(timeout);
        self
    }
    pub fn grace(mut self, grace: Duration) -> Self {
        self.grace = grace;
        self
    }
}

/// Variables a process inherits unless the request says otherwise.
pub const DEFAULT_INHERIT: &[&str] = &[
    "PATH",
    "HOME",
    "USER",
    "LOGNAME",
    "SHELL",
    "LANG",
    "LC_ALL",
    "TMPDIR",
    "TEMP",
    "TMP",
    "SystemRoot",
    "USERPROFILE",
    "COMSPEC",
    "TERM",
];

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum StreamKind {
    Stdout,
    Stderr,
    /// A pseudo-terminal merges both.
    Pty,
}

/// A piece of output, numbered so a subscriber can tell it missed some.
#[derive(Debug, Clone)]
pub struct Chunk {
    pub seq: u64,
    pub stream: StreamKind,
    pub data: Vec<u8>,
}
