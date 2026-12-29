//! Notebooks: the file (read and written by the app), trust (a notebook runs code only after the person
//! trusts it), and the project's kernel service, one kernel per notebook, on the project's own Python.

use std::path::{Path, PathBuf};

use files::Workspace;
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::notebook_service_client::NotebookServiceClient;
use workers::proto::runtime::v1::{ExecuteRequest, KernelInfo, KernelRequest, StartKernelRequest};
use workers::Role;

use crate::services::{map_worker, spec_for};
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

impl From<KernelInfo> for KernelState {
    fn from(k: KernelInfo) -> Self {
        Self {
            state: k.state,
            python: k.python,
            python_version: k.python_version,
            problem: k.problem,
            sandbox: k.sandbox,
        }
    }
}

fn status(s: tonic::Status) -> AppError {
    let code = match s.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, s.message().to_string())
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

struct Kernel {
    client: NotebookServiceClient<
        tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
    >,
    lease: workers::Lease,
    path: String,
    root: PathBuf,
    python: String,
}

async fn kernel(
    app: &App,
    state: &AppState,
    project_id: &str,
    path: &str,
    must_be_trusted: bool,
) -> Reply<Kernel> {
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
    // The service that hosts kernels is the app's; the kernel itself runs the project's Python.
    let spec = spec_for(app, state, project_id, Role::Notebook).await?;
    let python = crate::services::project_python(state, project_id)
        .await?
        .display()
        .to_string();
    let root = spec.project_root.clone();
    let absolute = full.display().to_string();
    let lease = state
        .workers
        .get(&spec, Some(&absolute))
        .await
        .map_err(map_worker)?;
    let client =
        NotebookServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(32 << 20);
    Ok(Kernel {
        client,
        lease,
        path: absolute,
        root,
        python,
    })
}

async fn start_request(
    state: &AppState,
    project_id: &str,
    k: &Kernel,
) -> Reply<StartKernelRequest> {
    Ok(StartKernelRequest {
        request_id: String::new(),
        path: k.path.clone(),
        python: k.python.clone(),
        working_dir: String::new(),
        env_json: String::new(),
        sandbox_json: crate::manifest::sandbox_for(&state.core, project_id, &k.root).await?,
    })
}

pub async fn notebook_start(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let mut k = kernel(app, state, &project_id, &path, true).await?;
    let request = start_request(state, &project_id, &k).await?;
    let _keep = &k.lease;
    Ok(k.client
        .start_kernel(request)
        .await
        .map_err(status)?
        .into_inner()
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
    if code.len() > 4 * 1024 * 1024 {
        return Err(AppError::invalid("That cell is too large to run."));
    }
    let mut k = kernel(app, state, &project_id, &path, true).await?;
    // The kernel starts when first needed.
    let started = k
        .client
        .start_kernel(start_request(state, &project_id, &k).await?)
        .await
        .map_err(status)?
        .into_inner();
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
    let mut stream = k
        .client
        .execute(ExecuteRequest {
            request_id: String::new(),
            path: k.path.clone(),
            code,
        })
        .await
        .map_err(status)?
        .into_inner();
    // The lease lives as long as the stream: the kernel is not evicted or stopped for idleness mid-cell.
    let _lease = &k.lease;
    loop {
        match stream.message().await {
            Ok(Some(event)) => {
                if events.send(event.event_json).is_err() {
                    // The window closed or the view went away: stop the cell.
                    drop(stream);
                    let _ = k
                        .client
                        .interrupt(KernelRequest {
                            request_id: String::new(),
                            path: k.path.clone(),
                        })
                        .await;
                    return Ok(());
                }
            }
            Ok(None) => return Ok(()),
            Err(s) => return Err(status(s)),
        }
    }
}

macro_rules! simple_kernel_command {
    ($name:ident, $method:ident) => {
        pub async fn $name(app: &App, project_id: String, path: String) -> Reply<KernelState> {
            let state = app.state();
            let mut k = kernel(&app, &state, &project_id, &path, false).await?;
            let request = KernelRequest {
                request_id: String::new(),
                path: k.path.clone(),
            };
            Ok(k.client
                .$method(request)
                .await
                .map_err(status)?
                .into_inner()
                .into())
        }
    };
}

simple_kernel_command!(notebook_interrupt, interrupt);
simple_kernel_command!(notebook_stop, stop);
simple_kernel_command!(notebook_kernel_state, get_kernel);

/// A fresh kernel: every variable is forgotten.
pub async fn notebook_restart(app: &App, project_id: String, path: String) -> Reply<KernelState> {
    let state = app.state();
    let mut k = kernel(app, state, &project_id, &path, true).await?;
    let request = start_request(state, &project_id, &k).await?;
    Ok(k.client
        .restart(request)
        .await
        .map_err(status)?
        .into_inner()
        .into())
}
