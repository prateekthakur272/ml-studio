use serde::Serialize;

#[derive(Debug, thiserror::Error, Serialize)]
#[serde(tag = "kind", content = "detail", rename_all = "snake_case")]
pub enum LinkError {
    /// The other side sent something that is not a framed message; the link cannot be trusted any more.
    #[error("{0}")]
    Protocol(String),
    #[error("{0}")]
    Start(String),
    #[error("{0}")]
    Connect(String),
    #[error("the connection is closed")]
    Closed,
    #[error("{0}")]
    TooLarge(String),
}

pub type Result<T> = std::result::Result<T, LinkError>;
