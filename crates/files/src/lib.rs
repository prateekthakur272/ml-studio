//! A project's files for the editor: safe paths, listing, reading, writing, searching, watching
//! (docs/rewrite/architecture.md). Nothing here runs a program.

mod error;
mod search;
mod watch;
mod workspace;

pub use error::{FilesError, Result};
pub use search::{fuzzy_score, SearchResult, TextMatch, TextQuery};
pub use watch::{watch, Watcher};
pub use workspace::{Entry, EntryKind, FileContent, Workspace, HIDDEN_DIRS, MAX_READ};

#[cfg(test)]
mod tests;
