//! Telling the app when files change on disk (another program, a git checkout, a training run).
//! Changes are gathered for a moment and reported once, as project-relative paths.

use std::path::Path;
use std::time::Duration;

use notify::RecursiveMode;
use notify_debouncer_mini::{new_debouncer, DebounceEventResult, Debouncer};

use crate::error::{FilesError, Result};
use crate::workspace::{to_slash, HIDDEN_DIRS};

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
            let mut paths: Vec<String> = events
                .into_iter()
                .filter_map(|e| e.path.strip_prefix(&base).ok().map(to_slash))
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
