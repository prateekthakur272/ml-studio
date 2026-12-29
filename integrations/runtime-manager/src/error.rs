use serde::Serialize;

#[derive(Debug, thiserror::Error, Serialize)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum RuntimeError {
    /// Something the user can fix (a bad package name, no environment yet).
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    ToolMissing(String),
    #[error("the interpreter could not be used: {0}")]
    Probe(String),
    /// A tool ran and failed; the message is its own explanation.
    #[error("{0}")]
    Failed(String),
    #[error("cancelled")]
    Cancelled,
    #[error("{0}")]
    Io(String),
}

pub type Result<T> = std::result::Result<T, RuntimeError>;

impl From<std::io::Error> for RuntimeError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e.to_string())
    }
}
impl From<supervisor::SupervisorError> for RuntimeError {
    fn from(e: supervisor::SupervisorError) -> Self {
        Self::Failed(e.to_string())
    }
}
