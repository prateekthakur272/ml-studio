//! Notebooks: the file (read and written by the app), trust (a notebook runs code only after the person
//! trusts it), and the notebook's kernel: one per notebook, on the project's own Python, started and confined by the host
//! (`integrations/jupyter`).

use std::path::{Path, PathBuf};

use files::Workspace;
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::Role;

use crate::{App, AppState, Channel};

type Reply<T> = Result<T, AppError>;

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct KernelState {
    /// none, starting, idle, busy or dead.
    pub state: String,
    pub python: String,
    pub python_version: String,
    /// Why the kernel is dead or could not start, when it is.
    pub problem: String,
    /// "confined", "confined, network allowed", or "none: " and the reason.
    pub sandbox: String,
}

impl From<jupyter::KernelInfo> for KernelState {
    fn from(k: jupyter::KernelInfo) -> Self {
        Self {
            state: k.state,
            python: k.python,
            python_version: k.python_version,
            problem: k.problem,
            sandbox: k.sandbox,
        }
    }
}

fn kernel_error(e: jupyter::Error) -> AppError {
    let code = match e.kind {
        jupyter::ErrorKind::Invalid | jupyter::ErrorKind::Busy => ErrorCode::InvalidRequest,
        jupyter::ErrorKind::DependencyMissing => ErrorCode::ToolMissing,
        jupyter::ErrorKind::Kernel => ErrorCode::Internal,
    };
    AppError::new(code, e.message)
}

async fn locate(state: &AppState, project_id: &str, path: &str) -> Reply<(Workspace, PathBuf)> {
    let project = state.core.projects.get(project_id).await?;
    let workspace = Workspace::new(Path::new(&project.root_path))
        .map_err(|e| AppError::new(ErrorCode::NotFound, e.to_string()))?;
    if !path.ends_with(".ipynb") {
        return Err(AppError::invalid("A notebook is a .ipynb file."));
    }
    let full = workspace
        .resolve(path)
        .map_err(|e| AppError::invalid(e.to_string()))?;
    Ok((workspace, full))
}

fn read_bytes(full: &Path) -> Reply<Vec<u8>> {
    std::fs::read(full).map_err(|e| {
        AppError::new(ErrorCode::NotFound, "The notebook could not be read.").with_details(e)
    })
}

/// Whether the notebook, as it is on disk now, may run code.
pub async fn notebook_trusted(app: &App, project_id: String, path: String) -> Reply<bool> {
    let state = app.state();
    let (_, full) = locate(state, &project_id, &path).await?;
    let bytes = read_bytes(&full)?;
    state
        .core
        .notebook_trust
        .is_trusted(&project_id, &path, &bytes)
        .await
}

/// The person trusts this notebook, as it is on disk now.
pub async fn notebook_trust(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    let (_, full) = locate(state, &project_id, &path).await?;
    let bytes = read_bytes(&full)?;
    state
        .core
        .notebook_trust
        .trust(&project_id, &path, &bytes)
        .await?;
    Ok(())
}

/// Saves the notebook. One the person trusted stays trusted when they save their own edits; the file is
/// written whole or not at all, and refused if it changed on disk since it was read.
pub async fn notebook_save(
    app: &App,
    project_id: String,
    path: String,
    text: String,
    expected_modified: Option<i64>,
) -> Reply<i64> {
    let state = app.state();
    let (workspace, _) = locate(state, &project_id, &path).await?;
    let was = state
        .core
        .notebook_trust
        .was_trusted(&project_id, &path)
        .await?;
    // What was trusted must be what is on disk now, or the edit is not ours to bless.
    let still_ours = if was {
        state
            .core
            .notebook_trust
            .is_trusted(
                &project_id,
                &path,
                &read_bytes(
                    &workspace
                        .resolve(&path)
                        .map_err(|e| AppError::invalid(e.to_string()))?,
                )
                .unwrap_or_default(),
            )
            .await?
    } else {
        false
    };
    let (p, t) = (path.clone(), text.clone());
    let modified = tokio::task::spawn_blocking(move || workspace.write(&p, &t, expected_modified))
        .await
        .map_err(|e| AppError::new(ErrorCode::Internal, "The save failed.").with_details(e))?
        .map_err(|e| {
            let code = match &e {
                files::FilesError::Conflict(_) => ErrorCode::Conflict,
                files::FilesError::NotFound(_) => ErrorCode::NotFound,
                files::FilesError::Io(_) => ErrorCode::Io,
                _ => ErrorCode::InvalidRequest,
            };
            AppError::new(code, e.to_string())
        })?;
    if still_ours {
        state
            .core
            .notebook_trust
            .trust(&project_id, &path, text.as_bytes())
            .await?;
    }
    Ok(modified)
}

/// What a kernel of a notebook needs to be started or used: the notebook, its project and the project's Python.
struct Notebook {
    /// The notebook's full path: the kernel's key.
    path: String,
    root: PathBuf,
    python: PathBuf,
}

async fn notebook(
    app: &App,
    state: &AppState,
    project_id: &str,
    path: &str,
    must_be_trusted: bool,
) -> Reply<Notebook> {
    let (_, full) = locate(state, project_id, path).await?;
    if must_be_trusted {
        let bytes = read_bytes(&full)?;
        if !state
            .core
            .notebook_trust
            .is_trusted(project_id, path, &bytes)
            .await?
        {
            return Err(AppError::new(ErrorCode::InvalidRequest, "This notebook is not trusted: it has not been trusted, or it was changed outside ML Studio since. Trust it to run its code."));
        }
    }
    // The kernel runs the project's Python, started and confined by the host.
    // Code that runs makes the project's Python when it has none; stopping or interrupting does not.
    let python = if must_be_trusted {
        crate::python::ensure_project_python(app, project_id).await?
    } else {
        crate::services::project_python(state, project_id).await?
    };
    let root = PathBuf::from(state.core.projects.get(project_id).await?.root_path);
    Ok(Notebook {
        path: full.display().to_string(),
        root,
        python,
    })
}

/// How to start the notebook's kernel: the project's Python, confined as the project's approved manifest says, with the
/// project's mounts by name in its environment.
async fn launch(state: &AppState, project_id: &str, n: &Notebook) -> Reply<jupyter::Launch> {
    // The mounts, by name, for the notebook's code: `json.loads(os.environ["MLSTUDIO_DATASETS"])["coco"]` is where the
    // dataset is (a path the kernel may read, never a copy).
    let names = |m: std::collections::BTreeMap<String, std::path::PathBuf>| {
        serde_json::Value::Object(
            m.into_iter()
                .map(|(k, v)| (k, serde_json::Value::String(v.display().to_string())))
                .collect(),
        )
        .to_string()
    };
    let env = std::collections::BTreeMap::from([
        (
            "MLSTUDIO_DATASETS".to_string(),
            names(crate::mounts::effective(&state.core, project_id, &n.root).await?),
        ),
        (
            "MLSTUDIO_DIRECTORIES".to_string(),
            names(crate::mounts::effective_directories(&state.core, project_id, &n.root).await?),
        ),
    ]);
    let policy = crate::access::policy_for(
        &state.core,
        project_id,
        &n.root,
        Role::Notebook,
        Some(&n.python),
    )
    .await?;
    let working_dir = Path::new(&n.path)
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| n.root.clone());
    Ok(jupyter::Launch {
        python: n.python.clone(),
        working_dir,
        env,
        policy,
        project_id: Some(project_id.to_string()),
    })
}

pub async fn notebook_start(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let n = notebook(app, state, &project_id, &path, true).await?;
    let launch = launch(state, &project_id, &n).await?;
    Ok(state
        .jupyter
        .start(&n.path, launch)
        .await
        .map_err(kernel_error)?
        .into())
}

/// Runs code in the notebook's kernel. Each event (output, result, error, done) arrives on `events` as JSON text.
/// Closing the channel interrupts the cell.
pub async fn notebook_execute(
    app: &App,
    project_id: String,
    path: String,
    code: String,
    events: Channel<String>,
) -> Reply<()> {
    let state = app.state();
    if code.len() > jupyter::MAX_CODE_BYTES {
        return Err(AppError::invalid("That cell is too large to run."));
    }
    let n = notebook(app, state, &project_id, &path, true).await?;
    // The kernel starts when first needed.
    let launch = launch(state, &project_id, &n).await?;
    let started = state
        .jupyter
        .start(&n.path, launch)
        .await
        .map_err(kernel_error)?;
    if started.state == "dead" {
        return Err(AppError::new(
            ErrorCode::Internal,
            if started.problem.is_empty() {
                "The kernel could not start.".into()
            } else {
                started.problem
            },
        ));
    }
    // If the window closes or the view goes away the cell is stopped: a refused send interrupts it.
    state
        .jupyter
        .execute(&n.path, &code, |event| {
            events.send(event.to_string()).is_ok()
        })
        .await
        .map_err(kernel_error)
}

pub async fn notebook_interrupt(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let n = notebook(app, state, &project_id, &path, false).await?;
    Ok(state.jupyter.interrupt(&n.path).await.into())
}

pub async fn notebook_stop(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let (_, full) = locate(state, &project_id, &path).await?;
    Ok(state.jupyter.stop(&full.display().to_string()).await.into())
}

pub async fn notebook_kernel_state(
    app: &App,
    project_id: String,
    path: String,
) -> Reply<KernelState> {
    let state = app.state();
    let (_, full) = locate(state, &project_id, &path).await?;
    Ok(state.jupyter.info(&full.display().to_string()).into())
}

/// A fresh kernel: every variable is forgotten.
pub async fn notebook_restart(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let n = notebook(app, state, &project_id, &path, true).await?;
    let launch = launch(state, &project_id, &n).await?;
    Ok(state
        .jupyter
        .restart(&n.path, Some(launch))
        .await
        .map_err(kernel_error)?
        .into())
}
