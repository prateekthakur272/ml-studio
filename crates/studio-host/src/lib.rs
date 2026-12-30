//! ML Studio's application layer without a window.
//!
//! Everything a UI can ask for lives here as plain async functions of the form `fn(app: &App, ...) -> Result<T,
//! AppError>`: projects, files, editor tools, notebooks, runs, workflows, the model registry, datasets, the
//! sandbox's access rules. The Tauri app wraps each one in a `#[tauri::command]` (`desktop-experimental/src-tauri`); the Flutter
//! app reaches them through the C interface in `crates/studio-bridge`. Neither wrapper holds a rule of its own.
//!
//! What a window would give (events, the folder the app was installed in) comes from a [`Platform`] that the
//! embedder supplies.

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use serde::Serialize;
use studio_core::Core;
use supervisor::{Config, Supervisor};

pub mod access;
pub mod api;
pub mod artifacts;
pub mod commands;
pub mod datasets;
pub mod devtools;
pub mod editor;
pub mod evaluation;
mod isolate;
pub mod jobs;
pub mod manifest;
pub mod model_registry;
pub mod model_viewer;
pub mod mounts;
pub mod notebooks;
pub mod playground;
pub mod preferences;
pub mod presets;
pub mod python;
mod requirements;
pub mod resources;
pub mod runtime_api;
pub mod services;
pub mod tables;
mod task_spec;
pub mod terminals;
pub mod workflows;

/// What the embedding application provides.
pub trait Platform: Send + Sync + 'static {
    /// Tells the UI something happened (`projects://changed`, `run://updated`, ...).
    fn emit(&self, event: &str, payload: serde_json::Value);
    /// Where the app's bundled files are (`runtime/`, `python/`), if it was installed with any.
    fn resource_dir(&self) -> Option<PathBuf>;
}

/// What every command can reach.
pub struct AppState {
    pub core: Core,
    pub supervisor: Supervisor,
    pub python: python::PythonState,
    pub workers: workers::WorkerPool,
    /// The notebooks' kernels: the host owns them, the runtime keeps none.
    pub jupyter: jupyter::Jupyter,
    pub editor: editor::EditorState,
    pub devtools: devtools::DevtoolsState,
    pub runs: jobs::RunsState,
    pub workflows: workflows::WorkflowsState,
    pub resources: resources::SharedResources,
}

struct Inner {
    platform: Arc<dyn Platform>,
    data_dir: PathBuf,
    state: AppState,
}

/// The running application: its state and its link to the window. Cheap to clone; clones are the same app.
#[derive(Clone)]
pub struct App {
    inner: Arc<Inner>,
}

impl App {
    /// Opens the app's folder `data_dir`, deals with what the last run left behind, and
    /// starts the supervisor and the worker pool. A folder that cannot be opened stops here with the reason.
    pub async fn start(data_dir: &Path, platform: Arc<dyn Platform>) -> Result<App, String> {
        let core = Core::open(data_dir).await.map_err(|error| {
            tracing::error!(%error, "cannot open the application folder");
            error.to_string()
        })?;
        // Every process goes through the supervisor, and its registry is kept in the database. What the last run
        // left behind is looked at first.
        access::sweep_scratch();
        let _ = core.runs.fail_interrupted().await;
        let _ = core.workflow_runs.fail_interrupted().await;
        let store = Arc::new(core.processes.clone());
        let supervisor = Supervisor::with_store(Config::default(), store.clone());
        let found = supervisor::reconcile(&supervisor, store.as_ref()).await;
        if !found.is_empty() {
            tracing::warn!(
                count = found.len(),
                "processes from the last run were found"
            );
        }
        let mut events = supervisor.events();
        let forward = platform.clone();
        tokio::spawn(async move {
            while let Ok(info) = events.recv().await {
                if let Ok(value) = serde_json::to_value(&info) {
                    forward.emit("process://changed", value);
                }
            }
        });
        let workers = workers::WorkerPool::new(supervisor.clone(), workers::PoolConfig::default());
        let jupyter = jupyter::Jupyter::new(supervisor.clone());
        tracing::info!(data_dir = %data_dir.display(), "started");
        Ok(App {
            inner: Arc::new(Inner {
                platform,
                data_dir: data_dir.to_path_buf(),
                state: AppState {
                    core,
                    supervisor,
                    python: python::PythonState::default(),
                    workers,
                    jupyter,
                    editor: editor::EditorState::default(),
                    devtools: devtools::DevtoolsState::default(),
                    runs: jobs::RunsState::default(),
                    workflows: Default::default(),
                    resources: Default::default(),
                },
            }),
        })
    }

    pub fn state(&self) -> &AppState {
        &self.inner.state
    }

    /// Tells the UI. A payload that cannot be written as JSON is dropped (and reported).
    pub fn emit<S: Serialize>(&self, event: &str, payload: S) -> Result<(), serde_json::Error> {
        let value = serde_json::to_value(payload)?;
        self.inner.platform.emit(event, value);
        Ok(())
    }

    /// The app's own folder for its database and what it downloads.
    pub fn data_dir(&self) -> &Path {
        &self.inner.data_dir
    }

    pub fn resource_dir(&self) -> Option<PathBuf> {
        self.inner.platform.resource_dir()
    }

    /// Stops what the app started, newest first.
    pub async fn shutdown(&self) {
        let state = self.state();
        state.jupyter.shutdown().await;
        state.workers.shutdown().await;
        state.supervisor.shutdown(Duration::from_secs(4)).await;
    }

    /// For code that holds an `App` and was written to look the state up (background tasks).
    pub fn try_state(&self) -> Option<&AppState> {
        Some(self.state())
    }
}

/// A one-way stream to the UI for one call (terminal output, kernel output, language-server messages). The embedder
/// makes it from whatever its UI offers; sending fails once the UI side is gone, which ends the sender's loop.
pub struct Channel<T> {
    send: Arc<dyn Fn(T) -> Result<(), ChannelClosed> + Send + Sync>,
}

/// The UI side of a [`Channel`] is gone.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChannelClosed;

impl<T> Clone for Channel<T> {
    fn clone(&self) -> Self {
        Self {
            send: self.send.clone(),
        }
    }
}

impl<T> Channel<T> {
    pub fn new(send: impl Fn(T) -> Result<(), ChannelClosed> + Send + Sync + 'static) -> Self {
        Self {
            send: Arc::new(send),
        }
    }

    pub fn send(&self, item: T) -> Result<(), ChannelClosed> {
        (self.send)(item)
    }
}

/// The crates the commands' types come from, so an embedder's wrappers can name them without depending on each.
pub mod deps {
    pub use {
        async_trait, base64, devtools, files, git, jupyter, monitor, projectfile, registry,
        runtime_manager, sandbox, serde, serde_json, studio_core, supervisor, tokio, tokio_util,
        tonic, ts_rs, workers, workflows,
    };
}
