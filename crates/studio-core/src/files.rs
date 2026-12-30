//! Reading and writing the files everything is kept in. Every write goes to a temporary file in the same folder and is
//! then renamed over the real one, so a reader (or a crash) never sees half a file. A file that cannot be read is an
//! error that names it; the lists built from folders skip it and say so in the log (`Problem`).

use std::io::Write;
use std::path::{Path, PathBuf};

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, ErrorCode, Result};

pub fn now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// A file that could not be used, and why: shown to the person, never hidden.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Problem {
    pub path: String,
    pub message: String,
}

fn unreadable(path: &Path, what: impl ToString) -> AppError {
    AppError::new(
        ErrorCode::Storage,
        format!("The file {} cannot be read.", path.display()),
    )
    .with_details(what)
}

/// An id that is safe to use as a file or folder name: letters, digits, `-`, `_`, up to 80 characters.
pub fn safe_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 80
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// Writes `bytes` to `path` whole-or-nothing (the folder is made if needed).
pub fn write_atomic(path: &Path, bytes: &[u8]) -> Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().to_string())
        .unwrap_or_default();
    let temp = path.with_file_name(format!(".{name}.{}.part", uuid::Uuid::new_v4().simple()));
    let result = (|| {
        let mut file = std::fs::File::create(&temp)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        std::fs::rename(&temp, path)
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&temp);
    }
    Ok(result?)
}

pub fn write_json<T: Serialize>(path: &Path, value: &T) -> Result<()> {
    let mut text = serde_json::to_string_pretty(value)?;
    text.push('\n');
    write_atomic(path, text.as_bytes())
}

fn read_text(path: &Path) -> Result<Option<String>> {
    match std::fs::read_to_string(path) {
        Ok(text) => Ok(Some(text)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(unreadable(path, e)),
    }
}

/// `None` when the file is not there; an error that names it when it is there and wrong.
pub fn read_json<T: DeserializeOwned>(path: &Path) -> Result<Option<T>> {
    match read_text(path)? {
        None => Ok(None),
        Some(text) => serde_json::from_str(&text)
            .map(Some)
            .map_err(|e| unreadable(path, e)),
    }
}

/// Appends one line (a JSON row) to a log-like file, made if needed.
pub fn append_line(path: &Path, line: &str) -> Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let mut file = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)?;
    file.write_all(line.as_bytes())?;
    file.write_all(b"\n")?;
    Ok(())
}

/// The sub-folders of `dir` (not hidden ones), by name; an absent folder has none.
pub fn subdirs(dir: &Path) -> Vec<PathBuf> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return vec![];
    };
    let mut out: Vec<PathBuf> = entries
        .flatten()
        .filter(|e| e.path().is_dir() && !e.file_name().to_string_lossy().starts_with('.'))
        .map(|e| e.path())
        .collect();
    out.sort();
    out
}

/// The lines in the last `bytes` of a file: whole lines only (a line cut by the start is dropped), empty when the file is
/// not there.
pub fn tail_lines(path: &Path, bytes: usize) -> Vec<String> {
    let Ok(data) = std::fs::read(path) else {
        return vec![];
    };
    let start = data.len().saturating_sub(bytes);
    let text = String::from_utf8_lossy(&data[start..]).to_string();
    let mut lines = text.lines();
    if start > 0 && data[start - 1] != b'\n' {
        lines.next();
    }
    lines.map(String::from).collect()
}

/// A path as stored in a record: relative to the project when it is inside it (so a moved or copied project still
/// works), as given otherwise.
pub fn store_path(root: &Path, path: &str) -> String {
    Path::new(path)
        .strip_prefix(root)
        .map(slashed)
        .unwrap_or_else(|_| path.to_string())
}

pub fn load_path(root: &Path, stored: &str) -> String {
    let path = Path::new(stored);
    // `/x/y` is a full path as written even on Windows, where it has no drive.
    if path.is_absolute() || stored.starts_with('/') {
        stored.to_string()
    } else {
        root.join(path).to_string_lossy().to_string()
    }
}

/// A path written with `/` on every system: what records and messages show, so they read the same everywhere.
pub fn slashed(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/")
}

/// A full path as shown in a problem list: with `/`, and without the `\\?\` Windows puts on canonical paths.
pub fn shown(path: &Path) -> String {
    let text = path.to_string_lossy();
    text.strip_prefix(r"\\?\")
        .unwrap_or(&text)
        .replace('\\', "/")
}

/// Removes a folder when the last clone of it is dropped (the temporary app folder of tests).
pub(crate) struct Cleanup(pub PathBuf);

impl Drop for Cleanup {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}
