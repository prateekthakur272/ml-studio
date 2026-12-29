use serde::Serialize;

#[derive(Debug, thiserror::Error, Serialize)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum WorkerError {
    /// The service could not be started (its own last words are in the message).
    #[error("{0}")]
    Start(String),
    #[error("{0}")]
    Connect(String),
    /// Crashed repeatedly: left alone until the user asks again.
    #[error("{0}")]
    CrashLoop(String),
    #[error("all {0} processes are busy; wait for one to finish")]
    Busy(usize),
    #[error("{0}")]
    Invalid(String),
    /// The project's permissions changed while the service was busy: it will start again under them when idle.
    #[error("{0}")]
    PolicyChanged(String),
    #[error("the application is shutting down")]
    Closed,
}

pub type Result<T> = std::result::Result<T, WorkerError>;

impl From<supervisor::SupervisorError> for WorkerError {
    fn from(e: supervisor::SupervisorError) -> Self {
        Self::Start(e.to_string())
    }
}

impl From<std::io::Error> for WorkerError {
    fn from(e: std::io::Error) -> Self {
        Self::Start(e.to_string())
    }
}
