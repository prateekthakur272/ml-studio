//! Telling the app when files change on disk (another program, a git checkout, a training run).
//! Changes are gathered for a moment and reported once, as project-relative paths.

use std::path::{Path, PathBuf};
use std::time::Duration;

use notify::RecursiveMode;
use notify_debouncer_mini::{new_debouncer, DebounceEventResult, Debouncer};

use crate::error::{FilesError, Result};
use crate::workspace::{to_slash, HIDDEN_DIRS};

/// The most files one new folder reports; a checkout of a huge tree is told as the folder, not as every file.
const MAX_LISTED: usize = 2000;

/// The files inside a folder that has just appeared. Some systems only start watching inside a new folder after
/// they have told of it, so what was written in the first moments is never announced on its own.
fn files_inside(folder: &Path, out: &mut Vec<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return;
    };
    for entry in entries.flatten() {
        if out.len() >= MAX_LISTED {
            return;
        }
        let path = entry.path();
        let name = entry.file_name();
        if HIDDEN_DIRS.contains(&name.to_string_lossy().as_ref()) {
            continue;
        }
        match entry.file_type() {
            Ok(kind) if kind.is_dir() => files_inside(&path, out),
            Ok(kind) if kind.is_file() => out.push(path),
            _ => {}
        }
    }
}

/// Stops watching when dropped.
pub struct Watcher {
    _debouncer: Debouncer<notify::RecommendedWatcher>,
}

pub fn watch(root: &Path, on_change: impl Fn(Vec<String>) + Send + 'static) -> Result<Watcher> {
    let root = std::fs::canonicalize(root)?;
    let base = root.clone();
    let mut debouncer = new_debouncer(
        Duration::from_millis(300),
        move |result: DebounceEventResult| {
            let Ok(events) = result else { return };
            let mut changed: Vec<PathBuf> = events.into_iter().map(|e| e.path).collect();
            let folders: Vec<PathBuf> = changed.iter().filter(|p| p.is_dir()).cloned().collect();
            for folder in folders {
                files_inside(&folder, &mut changed);
            }
            let mut paths: Vec<String> = changed
                .into_iter()
                .filter_map(|path| path.strip_prefix(&base).ok().map(to_slash))
                // Tool folders change constantly and nobody is looking at them.
                .filter(|p| !p.is_empty() && !p.split('/').any(|part| HIDDEN_DIRS.contains(&part)))
                // Our own half-written files.
                .filter(|p| {
                    !p.rsplit('/')
                        .next()
                        .is_some_and(|n| n.starts_with('.') && n.ends_with(".tmp"))
                })
                .collect();
            paths.sort();
            paths.dedup();
            if !paths.is_empty() {
                on_change(paths);
            }
        },
    )
    .map_err(|e| FilesError::Io(format!("Could not watch the project folder: {e}")))?;
    debouncer
        .watcher()
        .watch(&root, RecursiveMode::Recursive)
        .map_err(|e| FilesError::Io(format!("Could not watch the project folder: {e}")))?;
    Ok(Watcher {
        _debouncer: debouncer,
    })
}
