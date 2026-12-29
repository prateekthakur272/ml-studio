//! Training and evaluation runs. A run is a task of the project's Tasks service; this module starts it,
//! follows its events into the database (so the experiment record survives the window) and tells the UI.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde::Deserialize;
use serde_json::{json, Value};
use studio_core::runs::{CANCELLED, COMPLETED, FAILED};
use studio_core::{AppError, Core, ErrorCode, NewRun, Run};
use tokio_util::sync::CancellationToken;
use ts_rs::TS;
use workers::proto::runtime::v1::task_service_client::TaskServiceClient;
use workers::proto::runtime::v1::{CancelTaskRequest, StartTaskRequest, StreamTaskEventsRequest};
use workers::{Role, WorkerPool, WorkerSpec};

use crate::services::spec_for;
use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

/// The runs going now, so that they can be cancelled.
#[derive(Default)]
pub struct RunsState {
    pub(crate) active: Mutex<HashMap<String, CancellationToken>>,
}

#[derive(Debug, Clone, serde::Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct RunChanged {
    pub run_id: String,
    pub project_id: String,
}

#[derive(Debug, Clone, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct StartRun {
    pub project_id: String,
    /// `train` or `evaluate`.
    pub kind: String,
    pub name: String,
    /// What the task takes (dataset, model, epochs...). Paths are absolute; the folders of the run are
    /// filled in here, not by the UI.
    #[ts(type = "Record<string, unknown>")]
    pub config: Value,
}

/// The dataset a run reads: it lives outside the project and is mounted, not copied.
pub(crate) fn dataset_inputs(kind: &str, config: &Value) -> Vec<String> {
    match kind {
        "train" | "evaluate" => config
            .get("dataset")
            .and_then(Value::as_str)
            .map(String::from)
            .into_iter()
            .collect(),
        _ => vec![],
    }
}

/// The other files a run reads (weights, a model, a file to convert): the project's own, or ones the person allows.
pub(crate) fn file_inputs(kind: &str, config: &Value) -> Vec<String> {
    let keys: &[&str] = match kind {
        "train" => &["weights"],
        "evaluate" => &["model"],
        "convert" | "load" => &["source"],
        _ => &[],
    };
    keys.iter()
        .filter_map(|k| config.get(*k).and_then(Value::as_str).map(String::from))
        .collect()
}

pub(crate) fn task_type(kind: &str) -> Option<&'static str> {
    match kind {
        "train" => Some("train.classifier"),
        "evaluate" => Some("evaluate.model"),
        "convert" => Some("convert.pytorch_to_onnx"),
        "load" => Some("load.pickled_model"),
        _ => None,
    }
}

fn require_absolute(config: &Value, key: &str) -> Reply<()> {
    match config.get(key).and_then(Value::as_str) {
        Some(p) if Path::new(p).is_absolute() => Ok(()),
        _ => Err(AppError::invalid(format!(
            "'{key}' must be given as a full path."
        ))),
    }
}

/// The task's configuration: what the person chose, plus the places only the app decides.
pub(crate) fn task_config(
    kind: &str,
    name: &str,
    project_root: &Path,
    run_dir: &Path,
    chosen: &Value,
) -> Reply<Value> {
    let Some(object) = chosen.as_object() else {
        return Err(AppError::invalid("The settings of a run are an object."));
    };
    let mut config = Value::Object(object.clone());
    match kind {
        "train" => {
            require_absolute(&config, "dataset")?;
            let models = project_root.join("models");
            let map = config.as_object_mut().expect("object");
            map.insert("project".into(), json!(project_root));
            map.insert("run_dir".into(), json!(run_dir));
            map.insert("output_dir".into(), json!(models));
            map.insert("name".into(), json!(name));
        }
        "evaluate" => {
            require_absolute(&config, "model")?;
            require_absolute(&config, "dataset")?;
            let map = config.as_object_mut().expect("object");
            map.insert("output".into(), json!(run_dir.join("result.json")));
        }
        // Both run code from the model file, in the project's sandbox, on the project's Python. That is the person's
        // choice to make: nothing starts without `consent`, and the app, not the caller, says what is allowed.
        "convert" | "load" => {
            require_absolute(&config, "source")?;
            if config.get("consent").and_then(Value::as_bool) != Some(true) {
                return Err(AppError::invalid(
                    "This loads the model, which runs code from the file (in the project's sandbox). Confirm that you trust it first.",
                ));
            }
            let map = config.as_object_mut().expect("object");
            map.remove("consent");
            map.insert("allow_code_execution".into(), json!(true));
            map.insert("output_dir".into(), json!(project_root.join("models")));
            map.insert("project".into(), json!(project_root));
        }
        _ => {
            return Err(AppError::invalid(
                "A run is a training, an evaluation, a conversion or a load.",
            ))
        }
    }
    Ok(config)
}

pub(crate) fn new_id() -> String {
    // Time-ordered and unique enough for a local app; the store rejects a repeat.
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("run-{nanos:x}")
}

/// A run's file name part: letters, digits and dashes, so a name never leaves the project's folders.
fn file_safe(name: &str) -> String {
    let safe: String = name
        .trim()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '-'
            }
        })
        .collect();
    if safe.is_empty() {
        "run".into()
    } else {
        safe
    }
}

/// Follows one task to its end, writing what happens into the run's row. `changed` tells the UI.
#[allow(clippy::too_many_arguments)]
pub(crate) async fn drive(
    core: Core,
    pool: WorkerPool,
    spec: WorkerSpec,
    run_id: String,
    task_type: &'static str,
    config: Value,
    cancel: CancellationToken,
    changed: impl Fn() + Send + Sync,
) {
    let outcome = follow(
        &core, &pool, &spec, &run_id, task_type, &config, &cancel, &changed,
    )
    .await;
    if let Err(message) = outcome {
        // The task never reached an ending of its own: the service went away or never started it.
        let status = if cancel.is_cancelled() {
            CANCELLED
        } else {
            FAILED
        };
        let error = (status == FAILED).then_some(message.as_str());
        let _ = core
            .runs
            .finish(&run_id, status, None, error, &json!({}))
            .await;
    }
    changed();
}

#[allow(clippy::too_many_arguments)]
async fn follow(
    core: &Core,
    pool: &WorkerPool,
    spec: &WorkerSpec,
    run_id: &str,
    task_type: &'static str,
    config: &Value,
    cancel: &CancellationToken,
    changed: &(impl Fn() + Send + Sync),
) -> Result<(), String> {
    // The lease is held until the end, so the pool does not stop the service under a running task.
    let lease = pool.get(spec, None).await.map_err(|e| e.to_string())?;
    let mut client =
        TaskServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    client
        .start_task(StartTaskRequest {
            request_id: String::new(),
            task_id: run_id.to_string(),
            task_type: task_type.to_string(),
            configuration_json: config.to_string().into_bytes(),
        })
        .await
        .map_err(|s| s.message().to_string())?;
    let mut stream = client
        .stream_task_events(StreamTaskEventsRequest {
            task_id: run_id.to_string(),
        })
        .await
        .map_err(|s| s.message().to_string())?
        .into_inner();

    let mut cancel_sent = false;
    let mut last_log = Instant::now() - Duration::from_secs(1);
    let mut pending_log = false;
    loop {
        let event = tokio::select! {
            _ = cancel.cancelled(), if !cancel_sent => {
                cancel_sent = true;
                let _ = client
                    .cancel_task(CancelTaskRequest { request_id: String::new(), task_id: run_id.to_string() })
                    .await;
                continue;
            }
            // After a cancel the service has a little time to say it stopped.
            event = async {
                if cancel_sent {
                    match tokio::time::timeout(Duration::from_secs(30), stream.message()).await {
                        Ok(event) => event,
                        Err(_) => Err(tonic::Status::deadline_exceeded("The run did not stop when asked.")),
                    }
                } else {
                    stream.message().await
                }
            } => event,
        };
        let event = match event {
            Ok(Some(event)) => event,
            Ok(None) => return Err("The service closed without finishing the run.".into()),
            Err(status) => return Err(status.message().to_string()),
        };
        let payload: Value = serde_json::from_slice(&event.payload_json).unwrap_or(Value::Null);
        match event.event_type.as_str() {
            "metrics" => {
                let _ = core.runs.append_metric(run_id, &payload).await;
                changed();
            }
            "progress" => {
                if let Some(p) = payload.get("progress").and_then(Value::as_f64) {
                    let _ = core.runs.set_progress(run_id, p).await;
                    changed();
                }
            }
            "log" => {
                if let Some(text) = payload.get("text").and_then(Value::as_str) {
                    let _ = core.runs.append_log(run_id, text).await;
                    pending_log = true;
                    if last_log.elapsed() > Duration::from_millis(300) {
                        last_log = Instant::now();
                        pending_log = false;
                        changed();
                    }
                }
            }
            "status" => {
                let status = payload.get("status").and_then(Value::as_str).unwrap_or("");
                if matches!(status, "completed" | "failed" | "cancelled") {
                    let output = payload.get("output").and_then(Value::as_str);
                    let error = payload.get("error").and_then(Value::as_str);
                    let mut details = payload.clone();
                    if let Some(map) = details.as_object_mut() {
                        for key in ["status", "output", "error"] {
                            map.remove(key);
                        }
                    }
                    let _ = core
                        .runs
                        .finish(run_id, status, output, error, &details)
                        .await;
                    return Ok(());
                }
                changed();
            }
            _ => {}
        }
        if pending_log && last_log.elapsed() > Duration::from_millis(300) {
            last_log = Instant::now();
            pending_log = false;
            changed();
        }
    }
}

async fn launch(
    app: &App,
    state: &AppState,
    run: &Run,
    task: &'static str,
    config: Value,
) -> Reply<()> {
    let spec = spec_for(app, state, &run.project_id, Role::Tasks).await?;
    let token = CancellationToken::new();
    state
        .runs
        .active
        .lock()
        .expect("runs lock")
        .insert(run.id.clone(), token.clone());
    let (core, pool) = (state.core.clone(), state.workers.clone());
    let (handle, run_id, project_id) = (app.clone(), run.id.clone(), run.project_id.clone());
    tokio::spawn(async move {
        let notify = {
            let (handle, run_id, project_id) = (handle.clone(), run_id.clone(), project_id.clone());
            move || {
                let _ = handle.emit(
                    "runs://changed",
                    RunChanged {
                        run_id: run_id.clone(),
                        project_id: project_id.clone(),
                    },
                );
            }
        };
        drive(
            core,
            pool,
            spec,
            run_id.clone(),
            task,
            config,
            token,
            notify,
        )
        .await;
        if let Some(state) = handle.try_state() {
            state.runs.active.lock().expect("runs lock").remove(&run_id);
        }
    });
    Ok(())
}

pub(crate) async fn begin(
    app: &App,
    state: &AppState,
    start: StartRun,
    resumed_from: Option<&str>,
    reuse_dir: Option<PathBuf>,
) -> Reply<Run> {
    let task =
        task_type(&start.kind).ok_or_else(|| AppError::invalid("That is not a kind of run."))?;
    let project = state.core.projects.get(&start.project_id).await?;
    let id = new_id();
    let root = PathBuf::from(&project.root_path);
    let run_dir = reuse_dir.unwrap_or_else(|| {
        root.join("runs")
            .join(format!("{}-{}", file_safe(&start.name), &id[4..]))
    });
    // A dataset is named by what it is mounted as (or given by path); the run gets the full path.
    let chosen = crate::mounts::resolve_names(
        &state.core,
        &start.project_id,
        &root,
        &start.kind,
        &start.config,
    )
    .await?;
    let mut config = task_config(&start.kind, &start.name, &root, &run_dir, &chosen)?;
    // What the run reads outside the project needs the person's say-so before anything starts: a dataset is mounted,
    // any other file is allowed.
    crate::mounts::require_mounted(
        &state.core,
        &start.project_id,
        &dataset_inputs(&start.kind, &config),
    )
    .await?;
    crate::access::require(
        &state.core,
        &start.project_id,
        &file_inputs(&start.kind, &config),
    )
    .await?;
    if matches!(start.kind.as_str(), "train" | "convert" | "load") {
        // The training script (or the converter, or the loader) runs on the project's own Python (torch and the rest are the project's packages);
        // the service that starts it is the app's.
        let python = crate::services::project_python(state, &start.project_id).await?;
        config["python"] = json!(python.display().to_string());
    }
    std::fs::create_dir_all(&run_dir).map_err(|e| {
        AppError::new(ErrorCode::Io, "The run's folder could not be made.").with_details(e)
    })?;
    let run = state
        .core
        .runs
        .create(NewRun {
            id: &id,
            project_id: &start.project_id,
            kind: &start.kind,
            name: &start.name,
            config: &start.config,
            run_dir: &run_dir.display().to_string(),
            resumed_from,
        })
        .await?;
    if let Err(error) = launch(app, state, &run, task, config).await {
        // Nothing was started (no Python, no service): the run is recorded as failed, with the reason.
        let _ = state
            .core
            .runs
            .finish(&run.id, FAILED, None, Some(&error.message), &json!({}))
            .await;
        return Err(error);
    }
    state.core.runs.get(&run.id).await
}

pub async fn run_start(app: &App, start: StartRun) -> Reply<Run> {
    let state = app.state();
    begin(app, state, start, None, None).await
}

/// Continues a stopped training from its last checkpoint, in the same folder, as a new run.
pub async fn run_resume(app: &App, run_id: String) -> Reply<Run> {
    let state = app.state();
    let old = state.core.runs.get(&run_id).await?;
    if old.kind != "train" || old.status == "running" || old.status == COMPLETED {
        return Err(AppError::invalid(
            "Only a stopped or failed training can be resumed.",
        ));
    }
    let dir = PathBuf::from(&old.run_dir);
    if !dir.join("last.pt").is_file() {
        return Err(AppError::invalid(
            "This run saved no checkpoint to continue from.",
        ));
    }
    let mut config = old.config.clone();
    config["resume"] = json!(true);
    let start = StartRun {
        project_id: old.project_id,
        kind: old.kind,
        name: old.name,
        config,
    };
    begin(app, state, start, Some(&run_id), Some(dir)).await
}

pub async fn run_cancel(app: &App, run_id: String) -> Reply<()> {
    let state = app.state();
    let token = state
        .runs
        .active
        .lock()
        .expect("runs lock")
        .get(&run_id)
        .cloned();
    match token {
        Some(token) => {
            token.cancel();
            Ok(())
        }
        None => Err(AppError::invalid("That run is not going.")),
    }
}

pub async fn run_list(app: &App, project_id: String) -> Reply<Vec<Run>> {
    let state = app.state();
    state.core.runs.list(&project_id).await
}

pub async fn run_get(app: &App, run_id: String) -> Reply<Run> {
    let state = app.state();
    state.core.runs.get(&run_id).await
}

/// Removes the record. The run's folder stays (checkpoints are the person's files).
pub async fn run_delete(app: &App, run_id: String) -> Reply<()> {
    let state = app.state();
    state.core.runs.delete(&run_id).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_training_config_gets_the_app_chosen_places() {
        let root = Path::new("/p");
        let dir = Path::new("/p/runs/a");
        let config = task_config(
            "train",
            "m1",
            root,
            dir,
            &json!({"dataset": "/d", "epochs": 2}),
        )
        .unwrap();
        assert_eq!(config["project"], "/p");
        assert_eq!(config["run_dir"], "/p/runs/a");
        assert_eq!(config["output_dir"], "/p/models");
        assert_eq!(config["name"], "m1");
        assert_eq!(config["epochs"], 2);
    }

    #[test]
    fn the_app_decides_the_folders_not_the_caller() {
        let config = task_config(
            "train",
            "m",
            Path::new("/p"),
            Path::new("/p/r"),
            &json!({"dataset": "/d", "run_dir": "/etc", "output_dir": "/etc"}),
        )
        .unwrap();
        assert_eq!(config["run_dir"], "/p/r");
        assert_eq!(config["output_dir"], "/p/models");
    }

    #[test]
    fn paths_must_be_full_and_kinds_known() {
        let p = Path::new("/p");
        assert!(task_config("train", "m", p, p, &json!({"dataset": "rel"})).is_err());
        assert!(task_config("evaluate", "m", p, p, &json!({"model": "/m"})).is_err());
        assert!(task_config("bogus", "m", p, p, &json!({})).is_err());
        assert!(task_config("train", "m", p, p, &json!([1])).is_err());
        let ok = task_config(
            "evaluate",
            "m",
            p,
            Path::new("/p/r"),
            &json!({"model": "/m", "dataset": "/d"}),
        )
        .unwrap();
        assert_eq!(ok["output"], "/p/r/result.json");
    }

    #[test]
    fn run_folder_names_cannot_leave_the_project() {
        assert_eq!(file_safe("../../etc x"), "------etc-x");
        assert_eq!(file_safe("  "), "run");
    }

    /// With the real runtime (the same variables as the worker tests): ML_STUDIO_TEST_PYTHON and
    /// ML_STUDIO_TEST_RUNTIME. The `diagnostics.self_test` task stands for a long job.
    async fn real_run(
        steps: u32,
        cancel_after: Option<Duration>,
        task: &'static str,
        config: Value,
    ) -> Run {
        let python =
            PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").expect("ML_STUDIO_TEST_PYTHON"));
        let runtime =
            PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").expect("ML_STUDIO_TEST_RUNTIME"));
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        core.runs
            .create(NewRun {
                id: "run-1",
                project_id: &project.id,
                kind: "train",
                name: "t",
                config: &json!({"steps": steps}),
                run_dir: dir.path().to_str().unwrap(),
                resumed_from: None,
            })
            .await
            .unwrap();
        let supervisor = supervisor::Supervisor::new(supervisor::Config::default());
        let pool = WorkerPool::new(supervisor, workers::PoolConfig::default());
        let spec = WorkerSpec::new(Role::Tasks, &project.id, dir.path(), &python, &runtime);
        let token = CancellationToken::new();
        if let Some(after) = cancel_after {
            let token = token.clone();
            tokio::spawn(async move {
                tokio::time::sleep(after).await;
                token.cancel();
            });
        }
        let changes = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let counter = changes.clone();
        drive(
            core.clone(),
            pool.clone(),
            spec,
            "run-1".into(),
            task,
            config,
            token,
            move || {
                counter.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            },
        )
        .await;
        assert!(
            changes.load(std::sync::atomic::Ordering::SeqCst) >= 1,
            "the UI is told"
        );
        pool.shutdown().await;
        core.runs.get("run-1").await.unwrap()
    }

    #[tokio::test]
    #[ignore = "needs the real runtime: ML_STUDIO_TEST_PYTHON and ML_STUDIO_TEST_RUNTIME"]
    async fn a_real_task_runs_to_completion_and_is_recorded() {
        let run = real_run(
            5,
            None,
            "diagnostics.self_test",
            json!({"steps": 5, "step_seconds": 0.05}),
        )
        .await;
        assert_eq!(run.status, "completed", "{run:?}");
        assert_eq!(run.progress, 1.0);
        assert!(run.finished_at.is_some());
    }

    #[tokio::test]
    #[ignore = "needs the real runtime: ML_STUDIO_TEST_PYTHON and ML_STUDIO_TEST_RUNTIME"]
    async fn a_real_task_is_cancelled_when_asked() {
        let run = real_run(
            100,
            Some(Duration::from_millis(1500)),
            "diagnostics.self_test",
            json!({"steps": 100, "step_seconds": 0.2}),
        )
        .await;
        assert_eq!(run.status, "cancelled", "{run:?}");
        assert!(run.progress < 1.0);
    }

    #[tokio::test]
    #[ignore = "needs the real runtime: ML_STUDIO_TEST_PYTHON and ML_STUDIO_TEST_RUNTIME"]
    async fn a_task_the_service_refuses_is_recorded_as_failed_with_its_reason() {
        let run = real_run(1, None, "train.classifier", json!({"dataset": "relative"})).await;
        assert_eq!(run.status, "failed", "{run:?}");
        assert!(run.error.unwrap().contains("absolute path"));
    }

    async fn project_root_of(core: &Core, id: &str) -> String {
        core.projects.get(id).await.unwrap().root_path
    }

    /// A real training with torch: ML_STUDIO_TEST_TRAIN_PYTHON (an interpreter with the runtime's libraries and
    /// torch, torchvision, Pillow, onnx), ML_STUDIO_TEST_RUNTIME, and ML_STUDIO_TEST_TRAIN_DATA (a folder of
    /// class folders of images, made by a script: no one's photos).
    #[tokio::test]
    #[ignore = "needs torch: see the doc comment"]
    async fn a_real_training_records_its_metrics_makes_a_model_and_resumes() {
        let python = PathBuf::from(std::env::var("ML_STUDIO_TEST_TRAIN_PYTHON").unwrap());
        let runtime = PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let outside_data = std::env::var("ML_STUDIO_TEST_TRAIN_DATA").unwrap();
        // The project is in the home folder, which the sandbox hides from its services unless told otherwise.
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let dir = tempfile::Builder::new()
            .prefix(".mlstudio-real-training-")
            .tempdir_in(home)
            .unwrap();
        // The dataset is not part of the project: it stays where it is, outside, and is mounted by path.
        let datasets_home = tempfile::Builder::new()
            .prefix(".mlstudio-real-dataset-")
            .tempdir_in(PathBuf::from(std::env::var("HOME").unwrap()))
            .unwrap();
        let data_path = datasets_home.path().join("faces").display().to_string();
        assert!(std::process::Command::new("cp")
            .args(["-R", &outside_data, &data_path])
            .status()
            .unwrap()
            .success());
        let data = "faces".to_string(); // what a run says: the mounted name
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let pool = WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec = WorkerSpec::new(Role::Tasks, &project.id, dir.path(), &python, &runtime);
        let run_dir = dir.path().join("runs/t");
        std::fs::create_dir_all(&run_dir).unwrap();
        // Training runs on the project's own environment folder: point it at the one that has torch.
        let env_dir = dir.path();
        std::os::unix::fs::symlink(
            python.parent().unwrap().parent().unwrap(),
            env_dir.join(".venv"),
        )
        .unwrap();
        crate::mounts::mount_with(&core, &project.id, &data_path, Some("faces"))
            .await
            .unwrap();
        assert!(
            !dir.path().join("faces").exists() && !dir.path().join("data").exists(),
            "nothing was copied in"
        );
        // The service runs in the project's sandbox, as the app starts it; the training it starts inherits it.
        spec.sandbox = Some(
            crate::access::policy_for(
                &core,
                &project.id,
                Path::new(&project.root_path),
                Role::Tasks,
                Some(&dir.path().join(".venv/bin/python")),
            )
            .await
            .unwrap(),
        );
        let go = |id: &'static str, epochs: u32, resume: bool| {
            let (core, pool, spec, run_dir, root, pid, data, data_path) = (
                core.clone(),
                pool.clone(),
                spec.clone(),
                run_dir.clone(),
                dir.path().to_path_buf(),
                project.id.clone(),
                data.clone(),
                data_path.clone(),
            );
            async move {
                let named = json!({"dataset": data, "model": "simple_cnn", "epochs": epochs, "batch_size": 8,
                    "image_size": 32, "device": "cpu", "resume": resume});
                let chosen = crate::mounts::resolve_names(&core, &pid, &root, "train", &named)
                    .await
                    .unwrap();
                assert_eq!(
                    chosen["dataset"],
                    std::fs::canonicalize(&data_path)
                        .unwrap()
                        .display()
                        .to_string(),
                    "the name became the mounted path"
                );
                let config = task_config("train", "tiny", &root, &run_dir, &chosen).unwrap();
                core.runs
                    .create(NewRun {
                        id,
                        project_id: &pid,
                        kind: "train",
                        name: "tiny",
                        config: &chosen,
                        run_dir: run_dir.to_str().unwrap(),
                        resumed_from: None,
                    })
                    .await
                    .unwrap();
                drive(
                    core.clone(),
                    pool,
                    spec,
                    id.into(),
                    "train.classifier",
                    config,
                    CancellationToken::new(),
                    || {},
                )
                .await;
                core.runs.get(id).await.unwrap()
            }
        };
        let first = go("t1", 2, false).await;
        assert_eq!(first.status, "completed", "{first:?}");
        assert!(
            pool.status()
                .iter()
                .any(|w| w.sandbox == "confined (sandbox-exec)"),
            "the service that trained was confined: {:?}",
            pool.status()
        );
        let rows = first.metrics.as_array().unwrap();
        assert_eq!(rows.len(), 2, "{:?}", first.metrics);
        assert!(rows[0]["train_loss"].is_number(), "{:?}", rows[0]);
        let output = first.output.clone().expect("a model path");
        assert!(
            output.ends_with(".onnx") && Path::new(&output).is_file(),
            "{output}"
        );
        assert!(run_dir.join("last.pt").is_file());
        // A dataset in another folder of the home directory that the project was not given cannot be read by the
        // sandboxed service, whatever the training asks for.
        let other = tempfile::Builder::new()
            .prefix(".mlstudio-real-other-")
            .tempdir_in(PathBuf::from(std::env::var("HOME").unwrap()))
            .unwrap();
        let hidden = other.path().join("data").display().to_string();
        assert!(std::process::Command::new("cp")
            .args(["-R", &outside_data, &hidden])
            .status()
            .unwrap()
            .success());
        let chosen = json!({"dataset": hidden, "model": "simple_cnn", "epochs": 1, "batch_size": 8, "image_size": 32, "device": "cpu"});
        let denied_dir = dir.path().join("runs/denied");
        std::fs::create_dir_all(&denied_dir).unwrap();
        let config = task_config("train", "denied", dir.path(), &denied_dir, &chosen).unwrap();
        core.runs
            .create(NewRun {
                id: "t3",
                project_id: &project.id,
                kind: "train",
                name: "denied",
                config: &chosen,
                run_dir: denied_dir.to_str().unwrap(),
                resumed_from: None,
            })
            .await
            .unwrap();
        drive(
            core.clone(),
            pool.clone(),
            spec.clone(),
            "t3".into(),
            "train.classifier",
            config,
            CancellationToken::new(),
            || {},
        )
        .await;
        let denied = core.runs.get("t3").await.unwrap();
        assert_eq!(denied.status, "failed", "{denied:?}");
        assert!(!dir.path().join("models/denied.onnx").exists());
        // The model this training made goes into the registry as a copy with the numbers it had.
        let version = crate::model_registry::register_with(
            &core,
            crate::model_registry::RegisterModel {
                project_id: project.id.clone(),
                name: "tiny classifier".into(),
                path: None,
                run_id: Some("t1".into()),
                tags: vec!["synthetic".into()],
                notes: String::new(),
            },
        )
        .await
        .unwrap();
        let stored =
            crate::model_registry::file_of(&project_root_of(&core, &project.id).await, &version);
        assert_eq!(
            std::fs::read(&stored).unwrap(),
            std::fs::read(&output).unwrap()
        );
        assert!(
            version.metrics["train_loss"].is_number(),
            "{:?}",
            version.metrics
        );
        assert_eq!(
            registry::verify(&stored, &version.sha256).unwrap(),
            registry::Verdict::Intact
        );
        // Resume to 3 epochs: only the third is new.
        let second = go("t2", 3, true).await;
        assert_eq!(second.status, "completed", "{second:?}");
        let epochs: Vec<_> = second
            .metrics
            .as_array()
            .unwrap()
            .iter()
            .map(|r| r["epoch"].clone())
            .collect();
        assert_eq!(epochs, vec![json!(3)], "{:?}", second.metrics);
        pool.shutdown().await;
    }

    #[test]
    fn a_conversion_or_load_needs_consent_and_the_app_decides_what_it_may_do() {
        let (root, dir) = (Path::new("/p"), Path::new("/p/runs/x"));
        for kind in ["convert", "load"] {
            let refused =
                task_config(kind, "n", root, dir, &json!({"source": "/m.pt"})).unwrap_err();
            assert!(
                refused.message.contains("Confirm that you trust it"),
                "{kind}: {}",
                refused.message
            );
            let no = task_config(
                kind,
                "n",
                root,
                dir,
                &json!({"source": "/m.pt", "consent": false}),
            );
            assert!(no.is_err(), "{kind}: only a plain yes counts");
            let text = task_config(
                kind,
                "n",
                root,
                dir,
                &json!({"source": "/m.pt", "consent": "yes"}),
            );
            assert!(text.is_err(), "{kind}: a word is not a yes");
            assert!(
                task_config(
                    kind,
                    "n",
                    root,
                    dir,
                    &json!({"source": "m.pt", "consent": true})
                )
                .is_err(),
                "full paths only"
            );
            let ok = task_config(kind, "n", root, dir, &json!({"source": "/m.pt", "consent": true, "output_dir": "/etc", "project": "/x", "allow_code_execution": false, "input_shape": [1, 4]})).unwrap();
            assert_eq!(ok["allow_code_execution"], true, "set by the app");
            assert_eq!(
                (ok["output_dir"].as_str(), ok["project"].as_str()),
                (Some("/p/models"), Some("/p")),
                "not the caller's"
            );
            assert!(ok.get("consent").is_none());
            assert_eq!(ok["input_shape"], json!([1, 4]));
            assert_eq!(file_inputs(kind, &ok), vec!["/m.pt".to_string()]);
            assert!(dataset_inputs(kind, &ok).is_empty());
        }
        assert_eq!(task_type("convert"), Some("convert.pytorch_to_onnx"));
        assert_eq!(task_type("load"), Some("load.pickled_model"));
    }

    /// With torch (ML_STUDIO_TEST_TRAIN_PYTHON, which stands for the app's and the project's Python),
    /// ML_STUDIO_TEST_RUNTIME, a folder with `seq.pt`, `data.pkl` and `evil.pkl` (ML_STUDIO_TEST_CONSENT) and the
    /// path in the home folder that `evil.pkl` tries to create when it is loaded (ML_STUDIO_TEST_MARKER).
    #[tokio::test]
    #[ignore = "needs torch and the sample files: see the doc comment"]
    async fn a_real_conversion_and_a_real_load_run_in_the_sandbox_and_a_hostile_pickle_is_held() {
        let python = PathBuf::from(std::env::var("ML_STUDIO_TEST_TRAIN_PYTHON").unwrap());
        let runtime = PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let samples = PathBuf::from(std::env::var("ML_STUDIO_TEST_CONSENT").unwrap());
        let marker = PathBuf::from(std::env::var("ML_STUDIO_TEST_MARKER").unwrap());
        let _ = std::fs::remove_file(&marker);
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let dir = tempfile::Builder::new()
            .prefix(".mlstudio-real-consent-")
            .tempdir_in(home)
            .unwrap();
        for name in ["seq.pt", "data.pkl", "evil.pkl"] {
            std::fs::copy(samples.join(name), dir.path().join(name)).unwrap();
        }
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = PathBuf::from(&project.root_path);
        std::os::unix::fs::symlink(
            python.parent().unwrap().parent().unwrap(),
            root.join(".venv"),
        )
        .unwrap();
        let project_python = root.join(".venv/bin/python");
        let pool = WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec = WorkerSpec::new(Role::Tasks, &project.id, &root, &python, &runtime);
        spec.sandbox = Some(
            crate::access::policy_for(
                &core,
                &project.id,
                &root,
                Role::Tasks,
                Some(&project_python),
            )
            .await
            .unwrap(),
        );
        let go = |id: &'static str, kind: &'static str, chosen: Value| {
            let (core, pool, spec, root, pid, py) = (
                core.clone(),
                pool.clone(),
                spec.clone(),
                root.clone(),
                project.id.clone(),
                project_python.clone(),
            );
            async move {
                let dir = root.join("runs").join(id);
                std::fs::create_dir_all(&dir).unwrap();
                let mut config = task_config(kind, id, &root, &dir, &chosen).unwrap();
                config["python"] = json!(py.display().to_string());
                core.runs
                    .create(NewRun {
                        id,
                        project_id: &pid,
                        kind,
                        name: id,
                        config: &chosen,
                        run_dir: dir.to_str().unwrap(),
                        resumed_from: None,
                    })
                    .await
                    .unwrap();
                drive(
                    core.clone(),
                    pool,
                    spec,
                    id.into(),
                    task_type(kind).unwrap(),
                    config,
                    CancellationToken::new(),
                    || {},
                )
                .await;
                core.runs.get(id).await.unwrap()
            }
        };
        let tool = |code: &str| {
            let out = std::process::Command::new(&python)
                .args(["-c", code])
                .output()
                .unwrap();
            assert!(
                out.status.success(),
                "{}",
                String::from_utf8_lossy(&out.stderr)
            );
            String::from_utf8_lossy(&out.stdout).trim().to_string()
        };

        // A whole PyTorch model becomes an ONNX file in models/.
        let converted = go("c1", "convert", json!({"source": root.join("seq.pt").display().to_string(), "input_shape": [1, 4], "consent": true})).await;
        assert_eq!(converted.status, "completed", "{converted:?}");
        let onnx = converted.output.clone().unwrap();
        assert!(
            onnx.ends_with(".onnx") && Path::new(&onnx).starts_with(root.join("models")),
            "{onnx}"
        );
        assert_eq!(tool(&format!("import onnx; m = onnx.load({onnx:?}); onnx.checker.check_model(m); print(len(m.graph.node) > 0)")), "True");

        // A plain pickle becomes SafeTensors.
        let loaded = go(
            "l1",
            "load",
            json!({"source": root.join("data.pkl").display().to_string(), "consent": true}),
        )
        .await;
        assert_eq!(loaded.status, "completed", "{loaded:?}");
        let st = loaded.output.clone().unwrap();
        assert!(
            st.ends_with(".safetensors") && Path::new(&st).starts_with(root.join("models")),
            "{st}"
        );
        assert_eq!(tool(&format!("from safetensors.numpy import load_file; d = load_file({st:?}); print(sorted(d), d['w'].shape)")), "['b', 'w'] (2, 3)");

        // A control, so that what follows means something: loaded with no sandbox, this pickle does write the file.
        let control = std::process::Command::new(&python)
            .args([
                "-c",
                "import pickle, sys; pickle.load(open(sys.argv[1], 'rb'))",
                &root.join("evil.pkl").display().to_string(),
            ])
            .output()
            .unwrap();
        assert!(
            control.status.success(),
            "{}",
            String::from_utf8_lossy(&control.stderr)
        );
        assert!(
            marker.exists(),
            "the payload is live: unsandboxed, it writes in the home folder"
        );
        std::fs::remove_file(&marker).unwrap();
        // The same pickle, loaded by the app: it runs, in the sandbox, and cannot write in the home folder.
        let hostile = go(
            "l2",
            "load",
            json!({"source": root.join("evil.pkl").display().to_string(), "consent": true}),
        )
        .await;
        assert!(!marker.exists(), "the sandbox held: {hostile:?}");
        assert!(
            !dir.path().join("models/evil.safetensors").exists() || hostile.status == "completed"
        );
        pool.shutdown().await;
    }
}
