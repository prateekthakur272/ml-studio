//! The editor's side of a project: files, search, change watching, Git and Ruff. Thin commands over
//! `crates/files`, `crates/git` and `crates/runtime-manager`; every path is relative to the project and
//! checked by `files::Workspace`.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use files::{Entry, FileContent, FilesError, SearchResult, TextQuery, Watcher, Workspace};
use git::{Git, GitError, GitStatus};
use runtime_manager::{Diagnostic, RuntimeError};
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;

use crate::python::tool_dirs;
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

#[derive(Default)]
pub struct EditorState {
    watchers: Mutex<HashMap<String, Watcher>>,
    /// One text search at a time per project; a new one cancels the old.
    searches: Mutex<HashMap<String, Arc<AtomicBool>>>,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FilesChanged {
    pub project_id: String,
    pub paths: Vec<String>,
}

fn map_files(error: FilesError) -> AppError {
    let code = match &error {
        FilesError::Invalid(_) | FilesError::TooLarge(_) | FilesError::Binary(_) => {
            ErrorCode::InvalidRequest
        }
        FilesError::NotFound(_) => ErrorCode::NotFound,
        FilesError::Exists(_) => ErrorCode::AlreadyExists,
        FilesError::Conflict(_) => ErrorCode::Conflict,
        FilesError::Cancelled => ErrorCode::Cancelled,
        FilesError::Io(_) => ErrorCode::Io,
    };
    AppError::new(code, error.to_string())
}

fn map_git(error: GitError) -> AppError {
    let code = match &error {
        GitError::Missing => ErrorCode::ToolMissing,
        GitError::NotARepository => ErrorCode::NotFound,
        GitError::Failed(_) => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

fn map_runtime(error: RuntimeError) -> AppError {
    let code = match &error {
        RuntimeError::Invalid(_) => ErrorCode::InvalidRequest,
        RuntimeError::ToolMissing(_) => ErrorCode::ToolMissing,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

async fn workspace(state: &AppState, project_id: &str) -> Reply<Workspace> {
    let project = state.core.projects.get(project_id).await?;
    Workspace::new(Path::new(&project.root_path)).map_err(map_files)
}

/// Runs blocking file work off the async threads.
async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> Result<T, FilesError> + Send + 'static,
) -> Reply<T> {
    tokio::task::spawn_blocking(work)
        .await
        .map_err(|e| AppError::new(ErrorCode::Internal, "The file task failed.").with_details(e))?
        .map_err(map_files)
}

pub async fn list_dir(app: &App, project_id: String, path: String) -> Reply<Vec<Entry>> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || ws.list(&path)).await
}

pub async fn read_file(app: &App, project_id: String, path: String) -> Reply<FileContent> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || ws.read(&path)).await
}

/// Saves the file; `expected_modified` makes it refuse (`CONFLICT`) when the file changed on disk since it was read.
pub async fn write_file(
    app: &App,
    project_id: String,
    path: String,
    text: String,
    expected_modified: Option<i64>,
) -> Reply<i64> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || ws.write(&path, &text, expected_modified)).await
}

pub async fn create_entry(
    app: &App,
    project_id: String,
    path: String,
    directory: bool,
) -> Reply<()> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || {
        if directory {
            ws.create_dir(&path)
        } else {
            ws.create_file(&path)
        }
    })
    .await
}

pub async fn rename_entry(app: &App, project_id: String, from: String, to: String) -> Reply<()> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || ws.rename(&from, &to)).await
}

pub async fn delete_entry(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    blocking(move || ws.delete(&path)).await
}

pub async fn quick_open(
    app: &App,
    project_id: String,
    query: String,
    limit: Option<usize>,
) -> Reply<Vec<String>> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    let limit = limit.unwrap_or(50).min(200);
    blocking(move || Ok(ws.quick_open(&query, limit))).await
}

pub async fn search_text(
    app: &App,
    project_id: String,
    query: TextQuery,
    limit: Option<usize>,
) -> Reply<SearchResult> {
    let state = app.state();
    let ws = workspace(state, &project_id).await?;
    let cancel = Arc::new(AtomicBool::new(false));
    // A newer search replaces the one still running.
    if let Some(old) = state
        .editor
        .searches
        .lock()
        .unwrap()
        .insert(project_id.clone(), cancel.clone())
    {
        old.store(true, Ordering::Relaxed);
    }
    let limit = limit.unwrap_or(500).min(5000);
    let flag = cancel.clone();
    let result = blocking(move || ws.search_text(&query, limit, &flag)).await;
    let mut searches = state.editor.searches.lock().unwrap();
    if searches
        .get(&project_id)
        .is_some_and(|c| Arc::ptr_eq(c, &cancel))
    {
        searches.remove(&project_id);
    }
    result
}

pub fn cancel_search(app: &App, project_id: String) {
    let state = app.state();
    if let Some(flag) = state.editor.searches.lock().unwrap().get(&project_id) {
        flag.store(true, Ordering::Relaxed);
    }
}

/// Starts reporting changes made on disk (`files://changed`). Asking again restarts it.
pub async fn watch_project(app: &App, project_id: String) -> Reply<()> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let id = project_id.clone();
    let app_for_events = app.clone();
    let watcher = files::watch(Path::new(&project.root_path), move |paths| {
        let _ = app_for_events.emit(
            "files://changed",
            FilesChanged {
                project_id: id.clone(),
                paths,
            },
        );
    })
    .map_err(map_files)?;
    state
        .editor
        .watchers
        .lock()
        .unwrap()
        .insert(project_id, watcher);
    Ok(())
}

pub fn unwatch_project(app: &App, project_id: String) {
    let state = app.state();
    state.editor.watchers.lock().unwrap().remove(&project_id);
}

pub async fn git_status(app: &App, project_id: String) -> Reply<GitStatus> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let git = Git::new(state.supervisor.clone(), &tool_dirs()).map_err(map_git)?;
    git.status(Path::new(&project.root_path))
        .await
        .map_err(map_git)
}

/// The file as of the last commit (null when it is new), for comparing with the editor.
pub async fn git_head_text(app: &App, project_id: String, path: String) -> Reply<Option<String>> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let git = Git::new(state.supervisor.clone(), &tool_dirs()).map_err(map_git)?;
    git.head_text(Path::new(&project.root_path), &path)
        .await
        .map_err(map_git)
}

/// The project's root and its own Python (pinned by an approved manifest, else chosen in the app), checked now.
pub(crate) async fn python_of(state: &AppState, project_id: &str) -> Reply<(PathBuf, PathBuf)> {
    let project = state.core.projects.get(project_id).await?;
    let python = crate::services::project_python(state, project_id).await?;
    Ok((PathBuf::from(project.root_path), python))
}

/// Like `python_of`, for what starts the project's code or tools (the language server, the debugger): a project with no
/// Python gets its environment made first. Lint and format, which run on every edit, do not.
pub(crate) async fn python_of_making(app: &App, project_id: &str) -> Reply<(PathBuf, PathBuf)> {
    let project = app.state().core.projects.get(project_id).await?;
    let python = crate::python::ensure_project_python(app, project_id).await?;
    Ok((PathBuf::from(project.root_path), python))
}

/// Problems in the editor's text (unsaved edits included), by Ruff on the project's own Python.
pub async fn lint_file(
    app: &App,
    project_id: String,
    path: String,
    text: String,
) -> Reply<Vec<Diagnostic>> {
    let state = app.state();
    let (root, python) = python_of(state, &project_id).await?;
    runtime_manager::ruff_lint(&state.supervisor, &python, &root, &path, &text)
        .await
        .map_err(map_runtime)
}

pub async fn format_file(
    app: &App,
    project_id: String,
    path: String,
    text: String,
) -> Reply<String> {
    let state = app.state();
    let (root, python) = python_of(state, &project_id).await?;
    runtime_manager::ruff_format(&state.supervisor, &python, &root, &path, &text)
        .await
        .map_err(map_runtime)
}

async fn git_for(state: &AppState, project_id: &str) -> Reply<(Git, PathBuf)> {
    let project = state.core.projects.get(project_id).await?;
    let git = Git::new(state.supervisor.clone(), &tool_dirs()).map_err(map_git)?;
    Ok((git, PathBuf::from(project.root_path)))
}

/// Adds a file to the next commit.
pub async fn git_stage(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    let (git, root) = git_for(state, &project_id).await?;
    git.stage(&root, &path).await.map_err(map_git)
}

pub async fn git_unstage(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    let (git, root) = git_for(state, &project_id).await?;
    git.unstage(&root, &path).await.map_err(map_git)
}

/// Commits what is staged; returns Git's one-line summary of the commit.
pub async fn git_commit(app: &App, project_id: String, message: String) -> Reply<String> {
    let state = app.state();
    let (git, root) = git_for(state, &project_id).await?;
    git.commit(&root, &message).await.map_err(map_git)
}
