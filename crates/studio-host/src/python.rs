//! Python for a project: which interpreter it uses, and its own environment (uv).
//! Thin commands over `runtime-manager`; long changes run in the background and report by events.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use runtime_manager::{
    discover, probe, EnvState, Interpreter, InterpreterKind, ProbeCache, ProjectEnv, RuntimeError,
    Sources,
};
use serde::{Deserialize, Serialize};
use studio_core::{AppError, ErrorCode, InterpreterChoice};
use tokio_util::sync::CancellationToken;
use ts_rs::TS;

use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

/// What a project's own environment needs for ML Studio to run the project's code in it: `ipykernel` for notebook
/// kernels. The app's services (inspector, tables, inference...) do not run here: they use the app's Python, so
/// the project's environment holds the project's packages and little else.
pub(crate) const PROJECT_REQUIREMENTS: &[&str] = &["ipykernel"];

impl PythonState {
    pub fn cache(&self) -> std::sync::Arc<ProbeCache> {
        self.cache.clone()
    }
}

/// When `pyproject.toml` and `uv.lock` were last changed (none if missing).
type FileTimes = (Option<std::time::SystemTime>, Option<std::time::SystemTime>);

#[derive(Default)]
pub struct PythonState {
    cache: std::sync::Arc<ProbeCache>,
    /// One change at a time per project; the token cancels it.
    jobs: Mutex<HashMap<String, CancellationToken>>,
    /// The `pyproject.toml` and `uv.lock` times at which a project's packages were last found up to date, so a cell
    /// run does not ask uv every time.
    checked: Mutex<HashMap<String, FileTimes>>,
}

fn map(error: RuntimeError) -> AppError {
    let code = match &error {
        RuntimeError::Invalid(_) => ErrorCode::InvalidRequest,
        RuntimeError::NotFound(_) => ErrorCode::NotFound,
        RuntimeError::ToolMissing(_) => ErrorCode::ToolMissing,
        RuntimeError::Cancelled => ErrorCode::Cancelled,
        RuntimeError::Io(_) => ErrorCode::Io,
        RuntimeError::Probe(_) | RuntimeError::Failed(_) => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

/// Tools the editor runs on the project's Python (lint, format, language server, debugger).
const EDITOR_TOOLS: &[&str] = &["ruff", "basedpyright", "debugpy"];

pub(crate) fn requirements() -> Vec<String> {
    PROJECT_REQUIREMENTS
        .iter()
        .chain(EDITOR_TOOLS)
        .map(|t| t.to_string())
        .collect()
}

/// Folders searched for tools. A GUI app does not get the shell's PATH, so the usual places are added.
pub(crate) fn tool_dirs() -> Vec<PathBuf> {
    let mut dirs: Vec<PathBuf> = std::env::var_os("PATH")
        .map(|p| std::env::split_paths(&p).collect())
        .unwrap_or_default();
    if let Some(home) = std::env::var_os("HOME").map(PathBuf::from) {
        dirs.push(home.join(".local/bin"));
        dirs.push(home.join(".cargo/bin"));
        dirs.push(home.join("miniconda3/bin"));
        dirs.push(home.join("anaconda3/bin"));
    }
    for fixed in [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/conda/bin",
        "/usr/bin",
    ] {
        dirs.push(PathBuf::from(fixed));
    }
    dirs
}

/// The `uv` to use: `ML_STUDIO_UV` as given, else the one shipped with the app (`resources/uv/uv`), else one found on
/// the machine (a development setup).
fn find_uv(shipped: Option<&Path>) -> PathBuf {
    if let Some(chosen) = std::env::var_os("ML_STUDIO_UV").map(PathBuf::from) {
        return chosen;
    }
    if let Some(dir) = shipped {
        let own = dir
            .join("uv")
            .join(if cfg!(windows) { "uv.exe" } else { "uv" });
        if own.is_file() {
            return own;
        }
    }
    runtime_manager::find_tool("uv", &tool_dirs()).unwrap_or_else(|| PathBuf::from("uv"))
}

async fn root_of(state: &AppState, project_id: &str) -> Reply<PathBuf> {
    Ok(PathBuf::from(
        state.core.projects.get(project_id).await?.root_path,
    ))
}

fn env_of(app: &App, root: &Path) -> Reply<ProjectEnv> {
    let python_dir = app.data_dir().join("pythons");
    Ok(ProjectEnv {
        root: root.to_path_buf(),
        uv: find_uv(app.resource_dir().as_deref()),
        python_dir,
        runtime_requirements: requirements(),
        // What the project's file asks for; a file that cannot be read asks for nothing here (it is reported where it is used).
        python_version: projectfile::load(root)
            .ok()
            .flatten()
            .and_then(|m| m.python)
            .and_then(|p| p.version),
    })
}

fn kind_of(text: &str) -> InterpreterKind {
    match text {
        "uv" => InterpreterKind::Uv,
        "venv" => InterpreterKind::Venv,
        "conda" => InterpreterKind::Conda,
        "custom" => InterpreterKind::Custom,
        _ => InterpreterKind::System,
    }
}

fn kind_text(kind: InterpreterKind) -> &'static str {
    match kind {
        InterpreterKind::Uv => "uv",
        InterpreterKind::Venv => "venv",
        InterpreterKind::Conda => "conda",
        InterpreterKind::System => "system",
        InterpreterKind::Custom => "custom",
    }
}

/// Every interpreter the project could use (probed, so each is what it says).
pub async fn discover_interpreters(app: &App, project_id: String) -> Reply<Vec<Interpreter>> {
    let state = app.state();
    let root = root_of(state, &project_id).await?;
    let sources = Sources {
        path_dirs: tool_dirs(),
        conda: true,
        uv_pythons: true,
    };
    Ok(discover(&state.supervisor, &state.python.cache, &root, &sources).await)
}

/// The one the project uses, checked again now: null when none was chosen or it no longer works.
pub async fn get_interpreter(app: &App, project_id: String) -> Reply<Option<Interpreter>> {
    let state = app.state();
    let Some(choice) = crate::manifest::effective_interpreter(state, &project_id).await? else {
        return Ok(None);
    };
    Ok(probe(
        &state.supervisor,
        &state.python.cache,
        Path::new(&choice.path),
        kind_of(&choice.kind),
        None,
    )
    .await
    .ok())
}

/// Chooses an interpreter for the project, after running it once to make sure it is one.
pub async fn select_interpreter(
    app: &App,
    project_id: String,
    path: String,
    kind: String,
) -> Reply<Interpreter> {
    let state = app.state();
    crate::manifest::refuse_if_pinned(state, &project_id).await?;
    let found = probe(
        &state.supervisor,
        &state.python.cache,
        Path::new(&path),
        kind_of(&kind),
        None,
    )
    .await
    .map_err(map)?;
    if found.version_tuple() < (3, 9, 0) {
        return Err(AppError::invalid(format!(
            "{} is too old: ML Studio needs Python 3.9 or newer.",
            found.label
        )));
    }
    state
        .core
        .interpreters
        .set(
            &project_id,
            &InterpreterChoice {
                path: found.path.clone(),
                kind: kind_text(found.kind).into(),
            },
        )
        .await?;
    // Its services ran on the old interpreter: they start again on the new one when next used.
    state.workers.stop_project(&project_id).await;
    state.devtools.stop_language_server(&project_id);
    Ok(found)
}

pub async fn env_state(app: &App, project_id: String) -> Reply<EnvState> {
    let state = app.state();
    let env = env_of(app, &root_of(state, &project_id).await?)?;
    env.state(&state.supervisor).await.map_err(map)
}

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum EnvChange {
    Create { extras: Vec<String> },
    Add { requirements: Vec<String> },
    Remove { names: Vec<String> },
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct EnvProgress {
    pub project_id: String,
    pub line: String,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct EnvFinished {
    pub project_id: String,
    pub state: Option<EnvState>,
    pub error: Option<String>,
    pub cancelled: bool,
}

/// Starts a change to the project's environment in the background. Progress arrives as
/// `env://progress`, the end as `env://finished`. Only one change per project at a time.
pub async fn env_run(app: &App, project_id: String, change: EnvChange) -> Reply<()> {
    let state = app.state();
    let env = env_of(app, &root_of(state, &project_id).await?)?;
    let cancel = CancellationToken::new();
    {
        let mut jobs = state.python.jobs.lock().unwrap();
        if jobs.contains_key(&project_id) {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "Another change to this project's packages is still running.",
            ));
        }
        jobs.insert(project_id.clone(), cancel.clone());
    }
    let supervisor = state.supervisor.clone();
    let core = state.core.clone();
    let handle = app.clone();
    tokio::spawn(async move {
        let progress = {
            let (handle, project_id) = (handle.clone(), project_id.clone());
            move |line: &str| {
                let _ = handle.emit(
                    "env://progress",
                    EnvProgress {
                        project_id: project_id.clone(),
                        line: line.to_string(),
                    },
                );
            }
        };
        let result = match &change {
            EnvChange::Create { extras } => env.sync(&supervisor, extras, &cancel, progress).await,
            EnvChange::Add { requirements } => {
                env.add(&supervisor, requirements, &cancel, progress).await
            }
            EnvChange::Remove { names } => env.remove(&supervisor, names, &cancel, progress).await,
        };
        if let (Ok(done), EnvChange::Create { .. }) = (&result, &change) {
            // A project with no interpreter yet uses the one it just made.
            if let (true, Ok(None)) = (done.ready, core.interpreters.get(&project_id).await) {
                let _ = core
                    .interpreters
                    .set(
                        &project_id,
                        &InterpreterChoice {
                            path: env.python().display().to_string(),
                            kind: "uv".into(),
                        },
                    )
                    .await;
            }
        }
        let finished = match result {
            Ok(state) => EnvFinished {
                project_id: project_id.clone(),
                state: Some(state),
                error: None,
                cancelled: false,
            },
            Err(RuntimeError::Cancelled) => EnvFinished {
                project_id: project_id.clone(),
                state: None,
                error: None,
                cancelled: true,
            },
            Err(error) => {
                tracing::warn!(%error, "environment change failed");
                EnvFinished {
                    project_id: project_id.clone(),
                    state: None,
                    error: Some(error.to_string()),
                    cancelled: false,
                }
            }
        };
        let app_state = handle.state();
        app_state.python.jobs.lock().unwrap().remove(&project_id);
        if finished.state.is_some() {
            // The packages changed under its services: they start again when next used.
            app_state.workers.stop_project(&project_id).await;
            app_state.devtools.stop_language_server(&project_id);
        }
        let _ = handle.emit("env://finished", finished);
    });
    Ok(())
}

/// The project's own Python for code that is about to run in it (a kernel, a training, the language server). A project
/// with no Python yet, or whose own `.venv` is gone, gets its environment made now, without being asked: the person
/// asked to run something, and `uv` makes it in the background of that request (progress arrives as `env://progress`).
/// A Python the person chose or the manifest pins is never replaced: if it does not work, that is the error.
pub(crate) async fn ensure_project_python(app: &App, project_id: &str) -> Reply<PathBuf> {
    let state = app.state();
    let first = match crate::services::project_python(state, project_id).await {
        Ok(python) => {
            install_declared(app, project_id, &python).await;
            return Ok(python);
        }
        Err(error) => error,
    };
    let root = root_of(state, project_id).await?;
    let env = env_of(app, &root)?;
    let may_make = match crate::manifest::effective_interpreter(state, project_id).await? {
        None => true,
        Some(choice) => Path::new(&choice.path) == env.python(),
    };
    if !may_make {
        return Err(first);
    }
    let cancel = CancellationToken::new();
    {
        let mut jobs = state.python.jobs.lock().unwrap();
        if jobs.contains_key(project_id) {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "This project's Python is being made or changed. Try again when it has finished.",
            ));
        }
        jobs.insert(project_id.to_string(), cancel.clone());
    }
    let progress = {
        let (handle, project_id) = (app.clone(), project_id.to_string());
        move |line: &str| {
            let _ = handle.emit(
                "env://progress",
                EnvProgress {
                    project_id: project_id.clone(),
                    line: line.to_string(),
                },
            );
        }
    };
    let made = env.sync(&state.supervisor, &[], &cancel, progress).await;
    state.python.jobs.lock().unwrap().remove(project_id);
    let finished = match &made {
        Ok(done) => EnvFinished {
            project_id: project_id.to_string(),
            state: Some(done.clone()),
            error: None,
            cancelled: false,
        },
        Err(error) => EnvFinished {
            project_id: project_id.to_string(),
            state: None,
            error: Some(error.to_string()),
            cancelled: matches!(error, RuntimeError::Cancelled),
        },
    };
    let _ = app.emit("env://finished", finished);
    let done = made.map_err(map)?;
    if !done.ready {
        return Err(first);
    }
    // The project uses the Python it just got.
    if state.core.interpreters.get(project_id).await?.is_none() {
        state
            .core
            .interpreters
            .set(
                project_id,
                &InterpreterChoice {
                    path: env.python().display().to_string(),
                    kind: "uv".into(),
                },
            )
            .await?;
    }
    state.workers.stop_project(project_id).await;
    crate::services::project_python(state, project_id).await
}

/// Installs the packages `needed` that the project's own environment lacks, before a run that imports them starts
/// (the person asked to make a model; it should not end in "add torch, then try again"). `needed` is a fixed list of the
/// app's own (`requirements`), not names from code. A Python the person chose elsewhere is never installed into: the run
/// reports what is missing there. Progress is `env://progress`, the end `env://finished`.
pub(crate) async fn ensure_packages(
    app: &App,
    project_id: &str,
    python: &Path,
    needed: &[String],
) -> Reply<()> {
    let state = app.state();
    let root = root_of(state, project_id).await?;
    let env = env_of(app, &root)?;
    if needed.is_empty() || python != env.python() {
        return Ok(());
    }
    let have = env.state(&state.supervisor).await.map_err(map)?;
    let installed: std::collections::HashSet<String> = have
        .packages
        .iter()
        .map(|p| runtime_manager::normalise(&p.name))
        .collect();
    let missing: Vec<String> = needed
        .iter()
        .filter(|n| !installed.contains(&runtime_manager::normalise(n)))
        .cloned()
        .collect();
    if missing.is_empty() {
        return Ok(());
    }
    let cancel = CancellationToken::new();
    {
        let mut jobs = state.python.jobs.lock().unwrap();
        if jobs.contains_key(project_id) {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "This project's packages are being changed. Try again when that has finished.",
            ));
        }
        jobs.insert(project_id.to_string(), cancel.clone());
    }
    let say = {
        let (handle, id) = (app.clone(), project_id.to_string());
        move |line: &str| {
            let _ = handle.emit(
                "env://progress",
                EnvProgress {
                    project_id: id.clone(),
                    line: line.to_string(),
                },
            );
        }
    };
    say(&format!("Installing {}…", missing.join(", ")));
    let made = env.add(&state.supervisor, &missing, &cancel, &say).await;
    state.python.jobs.lock().unwrap().remove(project_id);
    let _ = app.emit(
        "env://finished",
        EnvFinished {
            project_id: project_id.to_string(),
            state: made.as_ref().ok().cloned(),
            error: made.as_ref().err().map(|e| e.to_string()),
            cancelled: matches!(made, Err(RuntimeError::Cancelled)),
        },
    );
    made.map_err(map)?;
    state.workers.stop_project(project_id).await;
    Ok(())
}

/// Installs the packages the project's `pyproject.toml` asks for when its own environment is behind it, before code
/// runs. Best effort: if it cannot (offline, a bad requirement), the code still runs on what is installed, and the
/// reason is in the log and on `env://finished`. It never touches a Python the person chose elsewhere.
async fn install_declared(app: &App, project_id: &str, python: &Path) {
    let state = app.state();
    let Ok(root) = root_of(state, project_id).await else {
        return;
    };
    let Ok(env) = env_of(app, &root) else { return };
    if python != env.python() {
        return;
    }
    let times = |name: &str| {
        std::fs::metadata(env.folder().join(name))
            .and_then(|m| m.modified())
            .ok()
    };
    let now = (times("pyproject.toml"), times("uv.lock"));
    if state.python.checked.lock().unwrap().get(project_id) == Some(&now) {
        return;
    }
    let cancel = CancellationToken::new();
    {
        let mut jobs = state.python.jobs.lock().unwrap();
        if jobs.contains_key(project_id) {
            return;
        }
        jobs.insert(project_id.to_string(), cancel.clone());
    }
    let handle = app.clone();
    let id = project_id.to_string();
    let result = env
        .install_declared(&state.supervisor, &cancel, |line| {
            let _ = handle.emit(
                "env://progress",
                EnvProgress {
                    project_id: id.clone(),
                    line: line.to_string(),
                },
            );
        })
        .await;
    state.python.jobs.lock().unwrap().remove(project_id);
    let installed = matches!(result, Ok(true));
    let error = result.as_ref().err().map(|e| e.to_string());
    if let Err(e) = &result {
        tracing::warn!(error = %e, "the project's packages could not be installed");
    } else {
        // Remember what was seen (the sync may have rewritten uv.lock).
        let after = (times("pyproject.toml"), times("uv.lock"));
        state
            .python
            .checked
            .lock()
            .unwrap()
            .insert(project_id.to_string(), after);
    }
    if installed {
        state.workers.stop_project(project_id).await;
    }
    if installed || error.is_some() {
        let _ = app.emit(
            "env://finished",
            EnvFinished {
                project_id: project_id.to_string(),
                state: None,
                error,
                cancelled: false,
            },
        );
    }
}

pub fn env_cancel(app: &App, project_id: String) -> Reply<()> {
    let state = app.state();
    if let Some(token) = state.python.jobs.lock().unwrap().get(&project_id) {
        token.cancel();
    }
    Ok(())
}

#[cfg(test)]
mod requirement_tests {
    use super::*;

    #[test]
    fn a_projects_environment_gets_what_its_code_needs_and_not_the_services_libraries() {
        let wanted = requirements();
        assert!(wanted.contains(&"ipykernel".to_string()), "kernels need it");
        for tool in ["ruff", "basedpyright", "debugpy"] {
            assert!(wanted.contains(&tool.to_string()), "{tool}");
        }
        for service_only in [
            "grpcio",
            "duckdb",
            "pyarrow",
            "h5py",
            "jupyter-client",
            "protobuf",
        ] {
            assert!(
                !wanted.iter().any(|w| w.starts_with(service_only)),
                "{service_only} belongs to the app's Python"
            );
        }
    }
}
