use serde::Serialize;

#[derive(Debug, thiserror::Error, Serialize)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum SupervisorError {
    #[error("no such process: {0}")]
    NotFound(String),
    #[error("the process has already ended")]
    NotRunning,
    #[error("{0}")]
    Invalid(String),
    #[error("could not start the process: {0}")]
    Spawn(String),
    #[error("{0}")]
    Io(String),
    #[error("{0}")]
    Unsupported(String),
}

pub type Result<T> = std::result::Result<T, SupervisorError>;

impl From<std::io::Error> for SupervisorError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e.to_string())
    }
}
