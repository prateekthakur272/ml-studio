//! The one error type that crosses the IPC boundary: a stable code, a message
//! for the user, and optional details for the log.

use serde::Serialize;
use ts_rs::TS;

#[derive(Debug, Clone, Copy, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
#[ts(export)]
pub enum ErrorCode {
    InvalidRequest,
    NotFound,
    AlreadyExists,
    Io,
    Storage,
    /// A tool the app needs (uv, a language server) is not installed.
    ToolMissing,
    Cancelled,
    /// A file changed on disk since it was opened.
    Conflict,
    /// The project asks for permissions the person has not approved (see `mlstudio.yaml`).
    Untrusted,
    /// An action needs to read a file or folder the project may not read yet; `details` lists the paths.
    NeedsAccess,
    Internal,
}

#[derive(Debug, Clone, Serialize, TS)]
#[ts(export)]
pub struct AppError {
    pub code: ErrorCode,
    pub message: String,
    pub details: Option<String>,
}

pub type Result<T> = std::result::Result<T, AppError>;

impl AppError {
    pub fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
            details: None,
        }
    }
    pub fn invalid(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::InvalidRequest, message)
    }
    pub fn not_found(message: impl Into<String>) -> Self {
        Self::new(ErrorCode::NotFound, message)
    }
    pub fn with_details(mut self, details: impl ToString) -> Self {
        self.details = Some(details.to_string());
        self
    }
}

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{:?}: {}", self.code, self.message)
    }
}
impl std::error::Error for AppError {}

impl From<sqlx::Error> for AppError {
    fn from(error: sqlx::Error) -> Self {
        AppError::new(ErrorCode::Storage, "The application database failed.").with_details(error)
    }
}
impl From<sqlx::migrate::MigrateError> for AppError {
    fn from(error: sqlx::migrate::MigrateError) -> Self {
        AppError::new(
            ErrorCode::Storage,
            "The application database could not be upgraded.",
        )
        .with_details(error)
    }
}
impl From<std::io::Error> for AppError {
    fn from(error: std::io::Error) -> Self {
        AppError::new(ErrorCode::Io, "A file operation failed.").with_details(error)
    }
}
impl From<serde_json::Error> for AppError {
    fn from(error: serde_json::Error) -> Self {
        AppError::new(ErrorCode::Internal, "Stored data could not be read.").with_details(error)
    }
}
