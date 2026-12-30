//! The Python services of a project, reached through the worker pool: each runs on the project's own
//! interpreter. Thin commands; the pool and the clients are in `crates/workers`.

use std::path::{Path, PathBuf};

use runtime_manager::{probe, InterpreterKind};
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
use workers::proto::runtime::v1::InspectArtifactRequest;
use workers::{Role, WorkerError, WorkerSpec, WorkerStatus};

use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

/// The first of these that holds the runtime's code (`run_service.py`): the environment's `ML_STUDIO_RUNTIME`,
/// the runtime shipped with the app, then (debug builds only) the repository's `runtime/` folder.
pub(crate) fn pick_runtime(
    candidates: &[Option<PathBuf>],
    explicit: &Option<PathBuf>,
) -> Option<PathBuf> {
    // A folder named explicitly is used as given, even if it is wrong: that way a typo is the error the person sees,
    // not a silent switch to another runtime.
    if let Some(dir) = explicit {
        return Some(dir.clone());
    }
    candidates
        .iter()
        .flatten()
        .find(|dir| dir.join("run_service.py").is_file())
        .cloned()
}

/// Where the runtime's code is: given by the environment (`scripts/dev.py run` sets it), or shipped with the app in
/// `resources/runtime`, or, in a debug build only, the `runtime/` folder of the source tree it was built from
/// (so a development build works without setup). Never searched for anywhere else.
pub(crate) fn runtime_dir(app: &App) -> Reply<PathBuf> {
    let explicit = std::env::var_os("ML_STUDIO_RUNTIME").map(PathBuf::from);
    let bundled = app.resource_dir().map(|d| d.join("runtime"));
    let source_tree = cfg!(debug_assertions).then(|| {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("runtime")
    });
    pick_runtime(&[bundled, source_tree], &explicit).ok_or_else(|| {
        AppError::new(
            ErrorCode::ToolMissing,
            "The Python services are not installed with this build of the app (set ML_STUDIO_RUNTIME to the runtime folder).",
        )
    })
}

pub(crate) fn map_worker(error: WorkerError) -> AppError {
    let code = match &error {
        WorkerError::Invalid(_) => ErrorCode::InvalidRequest,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

pub(crate) fn map_status(status: tonic::Status) -> AppError {
    let code = match status.code() {
        tonic::Code::InvalidArgument | tonic::Code::FailedPrecondition => ErrorCode::InvalidRequest,
        tonic::Code::NotFound => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    // The worker writes its messages for people; they are passed on as they are.
    AppError::new(code, status.message().to_string())
}

/// Where the app's own Python is, in order: `ML_STUDIO_PYTHON` (used as given), the one shipped with the app
/// (`resources/python`), then (debug builds only) the repository's `runtime/.venv`. It runs the app's services
/// (inspector, tables, datasets, inference, camera, tasks, notebook host) with the libraries they need. It is not
/// the project's Python and is never shown as a choice: a project's own code runs on the project's environment.
pub(crate) fn pick_python(
    candidates: &[Option<PathBuf>],
    explicit: &Option<PathBuf>,
) -> Option<PathBuf> {
    if let Some(path) = explicit {
        return Some(path.clone());
    }
    candidates.iter().flatten().find(|p| p.is_file()).cloned()
}

fn python_in(dir: &Path) -> PathBuf {
    if cfg!(windows) {
        dir.join("Scripts").join("python.exe")
    } else {
        dir.join("bin").join("python")
    }
}

/// What runs the app's services: the runtime built as a native executable, or Python running its source.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum Launcher {
    Executable(PathBuf),
    Python(PathBuf),
}

fn executable_name() -> &'static str {
    if cfg!(windows) {
        "mlstudio-service.exe"
    } else {
        "mlstudio-service"
    }
}

/// Which of the choices runs the services, in order: `ML_STUDIO_SERVICE` (an executable, used as given),
/// `ML_STUDIO_PYTHON` (a Python, used as given: how development points at its own), the executable shipped with the
/// app (`resources/service`), then Python (the one shipped with the app, or in a debug build the repository's venv).
pub(crate) fn pick_launcher(
    service_env: &Option<PathBuf>,
    python_env: &Option<PathBuf>,
    bundled_service: Option<PathBuf>,
    python: impl FnOnce() -> Option<PathBuf>,
) -> Option<Launcher> {
    if let Some(exe) = service_env {
        return Some(Launcher::Executable(exe.clone()));
    }
    if let Some(py) = python_env {
        return Some(Launcher::Python(py.clone()));
    }
    if let Some(exe) = bundled_service.filter(|p| p.is_file()) {
        return Some(Launcher::Executable(exe));
    }
    python().map(Launcher::Python)
}

pub(crate) fn app_launcher(app: &App) -> Reply<Launcher> {
    let bundled = app
        .resource_dir()
        .map(|d| d.join("service").join(executable_name()));
    pick_launcher(
        &std::env::var_os("ML_STUDIO_SERVICE").map(PathBuf::from),
        &std::env::var_os("ML_STUDIO_PYTHON").map(PathBuf::from),
        bundled,
        || app_python(app).ok(),
    )
    .ok_or_else(|| {
        AppError::new(
            ErrorCode::ToolMissing,
            "The app's services are not installed with this build (set ML_STUDIO_SERVICE to the runtime's executable, or ML_STUDIO_PYTHON to a Python that has the libraries in runtime/pyproject.toml; `scripts/dev.py setup runtime` makes one).",
        )
    })
}

/// The spec of an app service for [project_id], on whatever runs the app's services here.
pub(crate) fn service_spec(
    app: &App,
    role: Role,
    project_id: &str,
    root: &Path,
) -> Reply<WorkerSpec> {
    let runtime = runtime_dir(app)?;
    Ok(match app_launcher(app)? {
        Launcher::Executable(exe) => WorkerSpec::frozen(role, project_id, root, &exe, &runtime),
        Launcher::Python(python) => WorkerSpec::new(role, project_id, root, &python, &runtime),
    })
}

pub(crate) fn app_python(app: &App) -> Reply<PathBuf> {
    let explicit = std::env::var_os("ML_STUDIO_PYTHON").map(PathBuf::from);
    let bundled = app.resource_dir().map(|d| {
        let dir = d.join("python");
        if cfg!(windows) {
            dir.join("python.exe")
        } else {
            dir.join("bin").join("python")
        }
    });
    let source_tree = cfg!(debug_assertions).then(|| {
        python_in(
            &Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("..")
                .join("..")
                .join("runtime")
                .join(".venv"),
        )
    });
    pick_python(&[bundled, source_tree], &explicit).ok_or_else(|| {
        AppError::new(
            ErrorCode::ToolMissing,
            "The app's own Python is not installed with this build (set ML_STUDIO_PYTHON to a Python that has the libraries in runtime/pyproject.toml; `scripts/dev.py setup runtime` makes one).",
        )
    })
}

/// The project's own Python, for the project's own code (notebook kernels, training, the language server, the
/// debugger): the interpreter its manifest pins (once approved), else the one chosen in the app, checked now.
pub(crate) async fn project_python(state: &AppState, project_id: &str) -> Reply<PathBuf> {
    let choice = crate::manifest::effective_interpreter(state, project_id)
        .await?
        .ok_or_else(|| {
            AppError::new(
            ErrorCode::ToolMissing,
            "This project has no Python yet. Choose one, or create its environment in Packages.",
        )
        })?;
    let python = probe(
        &state.supervisor,
        &state.python.cache(),
        Path::new(&choice.path),
        InterpreterKind::Custom,
        None,
    )
    .await
    .map_err(|e| {
        AppError::new(
            ErrorCode::ToolMissing,
            format!("This project's Python does not work: {e}"),
        )
    })?;
    Ok(PathBuf::from(python.path))
}

/// The spec for an app service of this project. It runs on the app's Python, so it needs nothing from the
/// project's environment: a project with no Python can still inspect a model or open a table. The project's folder
/// and id tell it which project it serves.
pub(crate) async fn spec_for(
    app: &App,
    state: &AppState,
    project_id: &str,
    role: Role,
) -> Reply<WorkerSpec> {
    let project = state.core.projects.get(project_id).await?;
    let root = Path::new(&project.root_path);
    let mut spec = service_spec(app, role, project_id, root)?;
    spec.start_timeout = std::time::Duration::from_secs(90);
    // The service runs in the project's sandbox. Where it starts the project's own code (kernels, training) that
    // code's Python must be readable too, and the children inherit the sandbox.
    // Linux's sandbox gives a process an empty /dev, so a camera could not be listed there.
    if role != Role::Camera || cfg!(target_os = "macos") {
        let python = match role {
            Role::Notebook | Role::Tasks => project_python(state, project_id).await.ok(),
            _ => None,
        };
        spec.sandbox = Some(
            crate::access::policy_for(&state.core, project_id, root, role, python.as_deref())
                .await?,
        );
    }
    Ok(spec)
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ArtifactSummary {
    pub format: String,
    pub artifact_kind: String,
    pub model_name: String,
    pub framework: String,
    pub framework_version: String,
    pub support_level: String,
    pub warnings: Vec<String>,
    #[ts(type = "number")]
    pub size_bytes: u64,
    #[ts(type = "number")]
    pub node_count: u64,
}

/// Reads a model file with the project's inspector service (it never runs the model).
pub async fn inspect_artifact(
    app: &App,
    project_id: String,
    path: String,
) -> Reply<ArtifactSummary> {
    let state = app.state();
    if !Path::new(&path).is_absolute() {
        return Err(AppError::invalid("A model is given by its full path."));
    }
    crate::access::require(&state.core, &project_id, std::slice::from_ref(&path)).await?;
    let spec = spec_for(app, state, &project_id, Role::Inspector).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let mut client =
        InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(32 << 20);
    let reply = client
        .inspect_artifact(InspectArtifactRequest {
            request_id: uuid_like(),
            path,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(ArtifactSummary {
        format: reply.format,
        artifact_kind: reply.artifact_kind,
        model_name: reply.model_name,
        framework: reply.framework,
        framework_version: reply.framework_version,
        support_level: reply.support_level,
        warnings: reply.warnings,
        size_bytes: reply.size_bytes,
        node_count: reply.node_count,
    })
}

fn uuid_like() -> String {
    format!(
        "{:x}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    )
}

/// The service processes the pool keeps, for the Services view.
pub fn list_services(app: &App) -> Vec<WorkerStatus> {
    let state = app.state();
    state.workers.status()
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_native_executable_runs_the_services_unless_a_python_is_asked_for() {
        let dir = tempfile::tempdir().unwrap();
        let exe = dir.path().join("mlstudio-service");
        std::fs::write(&exe, "").unwrap();
        let py = Some(PathBuf::from("/dev/py"));
        // Nothing asked for: the one shipped with the app comes before any Python.
        assert_eq!(
            pick_launcher(&None, &None, Some(exe.clone()), || py.clone()),
            Some(Launcher::Executable(exe.clone()))
        );
        // A Python named in the environment is what development points at: it wins over the shipped executable.
        assert_eq!(
            pick_launcher(&None, &py, Some(exe.clone()), || None),
            Some(Launcher::Python(PathBuf::from("/dev/py")))
        );
        // An executable named in the environment wins over everything, even a missing file (a typo is the error seen).
        let named = Some(PathBuf::from("/no/such/mlstudio-service"));
        assert_eq!(
            pick_launcher(&named, &py, Some(exe.clone()), || py.clone()),
            Some(Launcher::Executable(PathBuf::from(
                "/no/such/mlstudio-service"
            )))
        );
        // A shipped executable that is not there is passed over for Python; nothing at all is no launcher.
        let absent = dir.path().join("absent");
        assert_eq!(
            pick_launcher(&None, &None, Some(absent.clone()), || py.clone()),
            Some(Launcher::Python(PathBuf::from("/dev/py")))
        );
        assert_eq!(pick_launcher(&None, &None, Some(absent), || None), None);
    }

    use super::*;

    fn runtime_in(dir: &Path) -> PathBuf {
        std::fs::create_dir_all(dir).unwrap();
        std::fs::write(dir.join("run_service.py"), "").unwrap();
        dir.to_path_buf()
    }

    #[test]
    fn the_environment_wins_then_the_bundled_runtime_then_the_source_tree() {
        let root = tempfile::tempdir().unwrap();
        let (bundled, tree) = (
            runtime_in(&root.path().join("bundled")),
            runtime_in(&root.path().join("tree")),
        );
        let env = root.path().join("env");
        assert_eq!(
            pick_runtime(
                &[Some(bundled.clone()), Some(tree.clone())],
                &Some(env.clone())
            ),
            Some(env),
            "named explicitly: used as given"
        );
        assert_eq!(
            pick_runtime(&[Some(bundled.clone()), Some(tree.clone())], &None),
            Some(bundled)
        );
        assert_eq!(
            pick_runtime(&[Some(root.path().join("none")), Some(tree.clone())], &None),
            Some(tree.clone())
        );
        assert_eq!(pick_runtime(&[None, Some(tree.clone())], &None), Some(tree));
    }

    #[test]
    fn nothing_is_invented_when_no_runtime_exists() {
        let root = tempfile::tempdir().unwrap();
        assert_eq!(
            pick_runtime(&[Some(root.path().join("a")), None], &None),
            None
        );
        assert_eq!(pick_runtime(&[], &None), None);
    }

    fn file_at(path: &Path) -> PathBuf {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, "").unwrap();
        path.to_path_buf()
    }

    #[test]
    fn the_apps_python_is_named_bundled_or_in_the_source_tree_and_never_the_projects() {
        let root = tempfile::tempdir().unwrap();
        let (bundled, tree) = (
            file_at(&root.path().join("b/bin/python")),
            file_at(&root.path().join("t/bin/python")),
        );
        let named = root.path().join("named/python");
        assert_eq!(
            pick_python(
                &[Some(bundled.clone()), Some(tree.clone())],
                &Some(named.clone())
            ),
            Some(named),
            "as given, even if wrong"
        );
        assert_eq!(
            pick_python(&[Some(bundled.clone()), Some(tree.clone())], &None),
            Some(bundled)
        );
        assert_eq!(
            pick_python(&[Some(root.path().join("gone")), Some(tree.clone())], &None),
            Some(tree)
        );
        assert_eq!(
            pick_python(&[None, Some(root.path().join("gone"))], &None),
            None
        );
    }

    #[cfg(debug_assertions)]
    #[test]
    fn a_debug_build_looks_for_the_apps_python_in_the_runtime_venv() {
        let venv = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("runtime")
            .join(".venv");
        assert!(python_in(&venv).ends_with(if cfg!(windows) {
            "Scripts/python.exe"
        } else {
            "bin/python"
        }));
    }

    #[cfg(debug_assertions)]
    #[test]
    fn a_debug_build_finds_the_repositorys_runtime_without_setup() {
        let tree = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("runtime");
        assert_eq!(
            pick_runtime(&[Some(tree.clone())], &None),
            Some(tree.clone())
        );
        assert!(
            tree.join("run_service.py").is_file(),
            "the runtime lives where the debug build looks"
        );
    }
}
