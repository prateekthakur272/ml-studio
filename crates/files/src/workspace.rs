//! A project's files, as the editor sees them. Every path is **relative to the project folder** and
//! checked: it cannot leave the folder by `..`, by an absolute path or by a symbolic link.

use std::path::{Component, Path, PathBuf};
use std::time::UNIX_EPOCH;

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{FilesError, Result};

/// What the explorer does not show: tool folders and caches nobody edits by hand.
pub const HIDDEN_DIRS: &[&str] = &[
    ".git",
    ".mlstudio",
    ".venv",
    "venv",
    "node_modules",
    "__pycache__",
    ".pytest_cache",
    ".ruff_cache",
    ".mypy_cache",
    "target",
    ".idea",
    ".DS_Store",
];
pub const MAX_READ: u64 = 5 * 1024 * 1024;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum EntryKind {
    File,
    Dir,
    Symlink,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Entry {
    pub name: String,
    /// Relative to the project, with `/` on every system.
    pub path: String,
    pub kind: EntryKind,
    #[ts(type = "number")]
    pub size: u64,
    /// Milliseconds since the epoch.
    #[ts(type = "number")]
    pub modified: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FileContent {
    pub path: String,
    pub text: String,
    #[ts(type = "number")]
    pub size: u64,
    /// Pass back when saving: the save is refused if the file changed since.
    #[ts(type = "number")]
    pub modified: i64,
    /// "\n" or "\r\n": kept when the file is written back.
    pub line_ending: String,
}

pub struct Workspace {
    root: PathBuf,
}

pub(crate) fn millis(meta: &std::fs::Metadata) -> i64 {
    meta.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub(crate) fn to_slash(path: &Path) -> String {
    path.components()
        .filter_map(|c| match c {
            Component::Normal(s) => Some(s.to_string_lossy().into_owned()),
            _ => None,
        })
        .collect::<Vec<_>>()
        .join("/")
}

fn is_binary(bytes: &[u8]) -> bool {
    bytes.iter().take(8192).any(|b| *b == 0)
}

impl Workspace {
    pub fn new(root: &Path) -> Result<Self> {
        let root = std::fs::canonicalize(root)
            .map_err(|_| FilesError::NotFound("The project folder does not exist.".into()))?;
        if !root.is_dir() {
            return Err(FilesError::Invalid("A project is a folder.".into()));
        }
        Ok(Self { root })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    /// The real path of a project-relative path, or an error if it would leave the project. The file
    /// need not exist (for creating), but its nearest existing parent must be inside the project.
    pub fn resolve(&self, relative: &str) -> Result<PathBuf> {
        if relative.contains('\0') {
            return Err(FilesError::Invalid("That is not a valid path.".into()));
        }
        let rel = Path::new(relative);
        if rel.is_absolute() || relative.starts_with('/') || relative.starts_with('\\') {
            return Err(FilesError::Invalid(
                "Paths are relative to the project folder.".into(),
            ));
        }
        let mut clean = PathBuf::new();
        for part in rel.components() {
            match part {
                Component::Normal(p) => clean.push(p),
                Component::CurDir => {}
                _ => {
                    return Err(FilesError::Invalid(
                        "A path cannot leave the project folder.".into(),
                    ))
                }
            }
        }
        let full = self.root.join(&clean);
        // The deepest part that exists, with links resolved, must still be inside the project.
        let mut probe = full.clone();
        while !probe.exists() && probe.symlink_metadata().is_err() {
            if !probe.pop() {
                break;
            }
        }
        let real = std::fs::canonicalize(&probe)?;
        if !real.starts_with(&self.root) {
            return Err(FilesError::Invalid(
                "That path leads outside the project folder.".into(),
            ));
        }
        Ok(full)
    }

    fn relative(&self, full: &Path) -> String {
        to_slash(full.strip_prefix(&self.root).unwrap_or(full))
    }

    /// The contents of one folder (not recursive): folders first, then files, each by name.
    pub fn list(&self, relative: &str) -> Result<Vec<Entry>> {
        let dir = self.resolve(relative)?;
        if !dir.exists() {
            return Err(FilesError::NotFound("That folder does not exist.".into()));
        }
        if !dir.is_dir() {
            return Err(FilesError::Invalid("That is not a folder.".into()));
        }
        let mut entries = vec![];
        for item in std::fs::read_dir(&dir)? {
            let item = item?;
            let name = item.file_name().to_string_lossy().into_owned();
            if HIDDEN_DIRS.contains(&name.as_str()) {
                continue;
            }
            let link = item.file_type()?.is_symlink();
            // What a link points at, if it still points at something.
            let meta = std::fs::metadata(item.path()).or_else(|_| item.metadata())?;
            let kind = if link && meta.is_file() {
                EntryKind::Symlink
            } else if meta.is_dir() {
                EntryKind::Dir
            } else {
                EntryKind::File
            };
            entries.push(Entry {
                path: self.relative(&item.path()),
                name,
                kind,
                size: meta.len(),
                modified: millis(&meta),
            });
        }
        entries.sort_by(|a, b| {
            let dir = |e: &Entry| e.kind == EntryKind::Dir;
            dir(b)
                .cmp(&dir(a))
                .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
        });
        Ok(entries)
    }

    pub fn read(&self, relative: &str) -> Result<FileContent> {
        let path = self.resolve(relative)?;
        let meta = std::fs::metadata(&path)?;
        if meta.is_dir() {
            return Err(FilesError::Invalid("That is a folder, not a file.".into()));
        }
        if meta.len() > MAX_READ {
            return Err(FilesError::TooLarge(format!(
                "This file is {} MB; the editor opens files up to {} MB.",
                meta.len() / (1024 * 1024),
                MAX_READ / (1024 * 1024)
            )));
        }
        let bytes = std::fs::read(&path)?;
        if is_binary(&bytes) {
            return Err(FilesError::Binary(
                "This looks like a binary file, which the text editor does not open.".into(),
            ));
        }
        let text = String::from_utf8(bytes)
            .map_err(|_| FilesError::Binary("This file is not UTF-8 text.".into()))?;
        let line_ending = if text.contains("\r\n") { "\r\n" } else { "\n" }.to_string();
        Ok(FileContent {
            path: self.relative(&path),
            text,
            size: meta.len(),
            modified: millis(&meta),
            line_ending,
        })
    }

    /// Writes the file, whole or not at all (a temporary file, then a rename). When `expected_modified`
    /// is given and the file has changed since, nothing is written and the result is `Conflict`.
    pub fn write(&self, relative: &str, text: &str, expected_modified: Option<i64>) -> Result<i64> {
        let path = self.resolve(relative)?;
        if let Ok(meta) = std::fs::metadata(&path) {
            if meta.is_dir() {
                return Err(FilesError::Invalid("That is a folder.".into()));
            }
            if let Some(expected) = expected_modified {
                if millis(&meta) != expected {
                    return Err(FilesError::Conflict(
                        "This file changed on disk since you opened it.".into(),
                    ));
                }
            }
        } else if expected_modified.is_some() {
            return Err(FilesError::Conflict(
                "This file was deleted since you opened it.".into(),
            ));
        }
        let parent = path
            .parent()
            .ok_or_else(|| FilesError::Invalid("No folder to write in.".into()))?;
        if !parent.is_dir() {
            return Err(FilesError::NotFound("The folder does not exist.".into()));
        }
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default();
        let temporary = parent.join(format!(".{name}.{}.tmp", std::process::id()));
        std::fs::write(&temporary, text)?;
        // Keep the permissions of the file being replaced.
        if let Ok(meta) = std::fs::metadata(&path) {
            let _ = std::fs::set_permissions(&temporary, meta.permissions());
        }
        std::fs::rename(&temporary, &path).inspect_err(|_| {
            let _ = std::fs::remove_file(&temporary);
        })?;
        Ok(millis(&std::fs::metadata(&path)?))
    }

    pub fn create_file(&self, relative: &str) -> Result<()> {
        let path = self.resolve(relative)?;
        std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(path)?;
        Ok(())
    }

    pub fn create_dir(&self, relative: &str) -> Result<()> {
        let path = self.resolve(relative)?;
        if path.exists() {
            return Err(FilesError::Exists(
                "Something with that name already exists.".into(),
            ));
        }
        std::fs::create_dir_all(path)?;
        Ok(())
    }

    /// Never replaces something that exists.
    pub fn rename(&self, from: &str, to: &str) -> Result<()> {
        let (from, to) = (self.resolve(from)?, self.resolve(to)?);
        if from == self.root {
            return Err(FilesError::Invalid(
                "The project folder itself cannot be renamed here.".into(),
            ));
        }
        if to.exists() {
            return Err(FilesError::Exists(
                "Something with that name already exists.".into(),
            ));
        }
        if let Some(parent) = to.parent() {
            if !parent.is_dir() {
                return Err(FilesError::NotFound(
                    "The destination folder does not exist.".into(),
                ));
            }
        }
        std::fs::rename(from, to)?;
        Ok(())
    }

    /// Deletes a file or a folder with everything in it. (A link is removed, never followed.)
    pub fn delete(&self, relative: &str) -> Result<()> {
        let path = self.resolve(relative)?;
        if path == self.root {
            return Err(FilesError::Invalid(
                "The project folder itself cannot be deleted here.".into(),
            ));
        }
        let meta = std::fs::symlink_metadata(&path)?;
        if meta.is_dir() {
            std::fs::remove_dir_all(path)?;
        } else {
            std::fs::remove_file(path)?;
        }
        Ok(())
    }
}
