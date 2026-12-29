use serde::Serialize;

#[derive(Debug, thiserror::Error, Serialize, PartialEq, Eq)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum FilesError {
    /// A request that cannot be right (a path outside the project, a bad pattern).
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Exists(String),
    /// The file changed on disk since it was read.
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    TooLarge(String),
    #[error("{0}")]
    Binary(String),
    #[error("{0}")]
    Io(String),
    #[error("cancelled")]
    Cancelled,
}

pub type Result<T> = std::result::Result<T, FilesError>;

impl From<std::io::Error> for FilesError {
    fn from(e: std::io::Error) -> Self {
        match e.kind() {
            std::io::ErrorKind::NotFound => {
                Self::NotFound("That file or folder does not exist.".into())
            }
            std::io::ErrorKind::PermissionDenied => Self::Io("Permission denied.".into()),
            std::io::ErrorKind::AlreadyExists => {
                Self::Exists("Something with that name already exists.".into())
            }
            _ => Self::Io(e.to_string()),
        }
    }
}
