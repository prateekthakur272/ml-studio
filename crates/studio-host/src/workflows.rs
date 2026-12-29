//! Workflows: saved chains of runs. The definition, its checks and the order of steps are in `crates/workflows`;
//! every step here is a real run (the same as one started from the Experiments tab), so its metrics, log and
//! output are in the run list.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use async_trait::async_trait;
use serde::Serialize;
use serde_json::{json, Value};
use studio_core::runs::{CANCELLED, COMPLETED};
use studio_core::{AppError, ErrorCode, WorkflowRun};
use tokio_util::sync::CancellationToken;
use ts_rs::TS;
use workflows::{
    Step, StepOutcome, StepRunner, StepStatus, Workflow, WorkflowState, WorkflowStatus,
};

use crate::jobs::{begin, task_config, StartRun};
use crate::App;

type Reply<T> = Result<T, AppError>;

#[derive(Default)]
pub struct WorkflowsState {
    active: Mutex<HashMap<String, CancellationToken>>,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct WorkflowChanged {
    pub workflow_run_id: String,
    pub project_id: String,
}

/// Where a project's workflows are: plain YAML files in the project, next to its code.
fn folder(project_root: &str) -> PathBuf {
    Path::new(project_root).join("workflows")
}

/// Where an earlier version kept them (as JSON, hidden in `.mlstudio`).
fn legacy_folder(project_root: &str) -> PathBuf {
    Path::new(project_root).join(".mlstudio").join("workflows")
}

fn listing(project_root: &str) -> workflows::store::Listing {
    workflows::store::migrate_json(&legacy_folder(project_root), &folder(project_root));
    workflows::store::list(&folder(project_root))
}

fn invalid(message: String) -> AppError {
    AppError::invalid(message)
}

/// Checks every step's settings the way a run would, before anything starts: a missing dataset in step 3 should
/// not be found after step 1 trained for an hour. Outputs that do not exist yet stand in as full paths.
pub(crate) fn preflight(workflow: &Workflow, project_root: &Path) -> Result<(), String> {
    let problems = workflows::validate(workflow);
    if !problems.is_empty() {
        return Err(problems.join(" "));
    }
    let stand_in: HashMap<String, String> = workflow
        .steps
        .iter()
        .map(|s| (s.id.clone(), format!("/pending/{}", s.id)))
        .collect();
    for step in &workflow.steps {
        let config = workflows::resolve(&step.config, &stand_in)?;
        task_config(
            &step.kind,
            &step.id,
            project_root,
            &project_root.join("runs/x"),
            &config,
        )
        .map_err(|e| format!("Step \"{}\": {}", step.id, e.message))?;
    }
    Ok(())
}

/// The workflow with each step's dataset, weights and model turned into full paths (see `projectfile`).
pub(crate) async fn resolve_paths(
    core: &studio_core::Core,
    project_id: &str,
    mut workflow: Workflow,
    root: &Path,
) -> Reply<Workflow> {
    for step in &mut workflow.steps {
        step.config =
            crate::mounts::resolve_names(core, project_id, root, &step.kind, &step.config).await?;
    }
    Ok(workflow)
}

/// Starts each step as a run and waits for it to end.
struct AppRunner {
    app: App,
    project_id: String,
    workflow: String,
}

#[async_trait]
impl StepRunner for AppRunner {
    async fn run(
        &self,
        step: &Step,
        config: Value,
        cancel: &CancellationToken,
        started: &(dyn Fn(&str) + Send + Sync),
    ) -> StepOutcome {
        let failed = |why: String, run_id: Option<String>| StepOutcome {
            status: StepStatus::Failed,
            run_id,
            output: None,
            error: Some(why),
        };
        let state = self.app.state();
        let start = StartRun {
            project_id: self.project_id.clone(),
            kind: step.kind.clone(),
            name: format!("{} - {}", self.workflow, step.id),
            config,
        };
        let run = match begin(&self.app, state, start, None, None).await {
            Ok(run) => run,
            Err(e) => return failed(e.message, None),
        };
        started(&run.id);
        let runs = &state.runs;
        wait_for_run(&state.core, &run.id, cancel, || {
            let token = runs.active.lock().expect("runs lock").get(&run.id).cloned();
            if let Some(token) = token {
                token.cancel();
            }
        })
        .await
    }
}

/// Waits until the run is no longer running and reports how it ended. When `cancel` is triggered, `stop` is
/// called once to stop the run, and the run gets a minute to end.
pub(crate) async fn wait_for_run(
    core: &studio_core::Core,
    run_id: &str,
    cancel: &CancellationToken,
    stop: impl Fn(),
) -> StepOutcome {
    let failed = |why: String| StepOutcome {
        status: StepStatus::Failed,
        run_id: Some(run_id.to_string()),
        output: None,
        error: Some(why),
    };
    let mut cancel_asked: Option<Instant> = None;
    loop {
        if cancel.is_cancelled() && cancel_asked.is_none() {
            cancel_asked = Some(Instant::now());
            stop();
        }
        match core.runs.get(run_id).await {
            Ok(now) if now.status != "running" => {
                return StepOutcome {
                    status: match now.status.as_str() {
                        COMPLETED => StepStatus::Completed,
                        CANCELLED => StepStatus::Cancelled,
                        _ => StepStatus::Failed,
                    },
                    run_id: Some(run_id.to_string()),
                    output: now.output,
                    error: now.error,
                };
            }
            Ok(_) => {}
            Err(e) => return failed(e.message),
        }
        if cancel_asked.is_some_and(|at| at.elapsed() > Duration::from_secs(60)) {
            return failed("The run did not stop when asked.".into());
        }
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
}

fn status_text(status: WorkflowStatus) -> &'static str {
    match status {
        WorkflowStatus::Running => "running",
        WorkflowStatus::Completed => "completed",
        WorkflowStatus::Failed => "failed",
        WorkflowStatus::Cancelled => "cancelled",
    }
}

pub async fn workflow_list(app: &App, project_id: String) -> Reply<workflows::store::Listing> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    Ok(listing(&project.root_path))
}

pub async fn workflow_save(app: &App, project_id: String, workflow: Workflow) -> Reply<()> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    workflows::store::save(&folder(&project.root_path), &workflow).map_err(invalid)
}

pub async fn workflow_delete(app: &App, project_id: String, name: String) -> Reply<()> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    workflows::store::delete(&folder(&project.root_path), &name).map_err(invalid)
}

/// Starts a saved workflow. It runs on in the background; the state is kept in the database and announced
/// with `workflows://changed`.
pub async fn workflow_start(app: &App, project_id: String, name: String) -> Reply<WorkflowRun> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let root = Path::new(&project.root_path);
    // Make sure an earlier version's JSON file is found under its new home.
    let _ = listing(&project.root_path);
    let workflow = workflows::store::load(&folder(&project.root_path), &name).map_err(invalid)?;
    // Dataset names and relative paths become full paths here, so the same file runs in any clone.
    let workflow = resolve_paths(&state.core, &project_id, workflow, root).await?;
    preflight(&workflow, root).map_err(invalid)?;
    let datasets: Vec<String> = workflow
        .steps
        .iter()
        .flat_map(|s| crate::jobs::dataset_inputs(&s.kind, &s.config))
        .collect();
    let files: Vec<String> = workflow
        .steps
        .iter()
        .flat_map(|s| crate::jobs::file_inputs(&s.kind, &s.config))
        .collect();
    crate::mounts::require_mounted(&state.core, &project_id, &datasets).await?;
    crate::access::require(&state.core, &project_id, &files).await?;
    let id = format!("wf-{}", &crate::jobs::new_id()[4..]);
    let initial = WorkflowState {
        status: WorkflowStatus::Running,
        steps: workflow
            .steps
            .iter()
            .map(|s| workflows::StepState {
                id: s.id.clone(),
                status: StepStatus::Pending,
                run_id: None,
                output: None,
                error: None,
            })
            .collect(),
    };
    let record = state
        .core
        .workflow_runs
        .create(
            &id,
            &project_id,
            &workflow.name,
            &json!(workflow),
            &json!(initial),
        )
        .await?;
    let token = CancellationToken::new();
    state
        .workflows
        .active
        .lock()
        .expect("workflows lock")
        .insert(id.clone(), token.clone());

    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<WorkflowState>();
    let (core, handle) = (state.core.clone(), app.clone());
    let (persist_id, persist_project) = (id.clone(), project_id.clone());
    let persister = tokio::spawn(async move {
        while let Some(latest) = rx.recv().await {
            let _ = core
                .workflow_runs
                .update(&persist_id, status_text(latest.status), &json!(latest))
                .await;
            let _ = handle.emit(
                "workflows://changed",
                WorkflowChanged {
                    workflow_run_id: persist_id.clone(),
                    project_id: persist_project.clone(),
                },
            );
        }
    });
    let runner = AppRunner {
        app: app.clone(),
        project_id,
        workflow: workflow.name.clone(),
    };
    let finish_id = id;
    let handle = app.clone();
    tokio::spawn(async move {
        let sender = tx.clone();
        let last = workflows::execute(&workflow, &runner, &token, &move |s| {
            let _ = sender.send(s.clone());
        })
        .await;
        drop(tx);
        let _ = persister.await;
        let _ = last;
        if let Some(state) = handle.try_state() {
            state
                .workflows
                .active
                .lock()
                .expect("workflows lock")
                .remove(&finish_id);
        }
    });
    Ok(record)
}

pub async fn workflow_cancel(app: &App, workflow_run_id: String) -> Reply<()> {
    let state = app.state();
    let token = state
        .workflows
        .active
        .lock()
        .expect("workflows lock")
        .get(&workflow_run_id)
        .cloned();
    match token {
        Some(t) => {
            t.cancel();
            Ok(())
        }
        None => Err(AppError::new(
            ErrorCode::InvalidRequest,
            "That workflow is not running.",
        )),
    }
}

pub async fn workflow_runs(app: &App, project_id: String) -> Reply<Vec<WorkflowRun>> {
    let state = app.state();
    state.core.workflow_runs.list(&project_id).await
}

pub async fn workflow_run_get(app: &App, workflow_run_id: String) -> Reply<WorkflowRun> {
    let state = app.state();
    state.core.workflow_runs.get(&workflow_run_id).await
}

#[cfg(test)]
mod tests {
    use super::*;

    fn flow(model: Value) -> Workflow {
        Workflow {
            name: "f".into(),
            steps: vec![
                Step {
                    id: "train".into(),
                    kind: "train".into(),
                    needs: vec![],
                    config: json!({"dataset": "/d", "epochs": 1}),
                },
                Step {
                    id: "check".into(),
                    kind: "evaluate".into(),
                    needs: vec!["train".into()],
                    config: json!({"model": model, "dataset": "/d"}),
                },
            ],
        }
    }

    #[tokio::test]
    async fn names_and_relative_paths_in_a_workflow_become_full_paths_from_the_manifest() {
        let dir = tempfile::tempdir().unwrap();
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = &PathBuf::from(&project.root_path);
        std::fs::write(
            root.join("mlstudio.yaml"),
            "version: 1\nname: x\ndatasets:\n  faces: data/faces\n",
        )
        .unwrap();
        let mut w = flow(json!({"from": "train"}));
        w.steps[0].config = json!({"dataset": "faces", "epochs": 1});
        w.steps[1].config = json!({"model": {"from": "train"}, "dataset": "data/other"});
        let done = resolve_paths(&core, &project.id, w, root).await.unwrap();
        assert_eq!(
            done.steps[0].config["dataset"],
            root.join("data/faces").display().to_string()
        );
        assert_eq!(
            done.steps[1].config["dataset"],
            root.join("data/other").display().to_string()
        );
        assert_eq!(done.steps[1].config["model"], json!({"from": "train"}));
        // The result passes the same checks a run makes, so a relative workflow can start.
        assert!(preflight(&done, root).is_ok());
        // A manifest that cannot be read stops it with the reason, not with guessed paths.
        std::fs::write(root.join("mlstudio.yaml"), "version: 1\nname: x\noops: 1\n").unwrap();
        let e = resolve_paths(&core, &project.id, flow(json!({"from": "train"})), root)
            .await
            .unwrap_err();
        assert!(
            e.message.contains("mlstudio.yaml") && e.message.contains("oops"),
            "{}",
            e.message
        );
    }

    #[test]
    fn a_workflow_is_checked_as_the_runs_would_be_before_anything_starts() {
        let root = Path::new("/p");
        assert!(preflight(&flow(json!({"from": "train"})), root).is_ok());
        // A step whose settings a run would refuse is found now, not after the training.
        let mut bad = flow(json!({"from": "train"}));
        bad.steps[0].config = json!({"epochs": 1});
        let e = preflight(&bad, root).unwrap_err();
        assert!(e.contains("Step \"train\"") && e.contains("dataset"), "{e}");
        let relative = flow(json!("model.onnx"));
        assert!(preflight(&relative, root).unwrap_err().contains("model"));
        let mut cyc = flow(json!({"from": "train"}));
        cyc.steps[0].needs = vec!["check".into()];
        assert!(preflight(&cyc, root).unwrap_err().contains("circle"));
    }

    fn copy_dir(from: &Path, to: &Path) {
        std::fs::create_dir_all(to).unwrap();
        for entry in std::fs::read_dir(from).unwrap() {
            let entry = entry.unwrap();
            let target = to.join(entry.file_name());
            if entry.file_type().unwrap().is_dir() {
                copy_dir(&entry.path(), &target);
            } else {
                std::fs::copy(entry.path(), target).unwrap();
            }
        }
    }

    /// A real workflow: train with torch, then evaluate the model that training made. Needs the variables of the
    /// training test in `jobs.rs` (ML_STUDIO_TEST_TRAIN_PYTHON, ML_STUDIO_TEST_RUNTIME, ML_STUDIO_TEST_TRAIN_DATA).
    struct Real {
        core: studio_core::Core,
        pool: workers::WorkerPool,
        spec: workers::WorkerSpec,
        root: PathBuf,
        project_id: String,
        count: Mutex<u32>,
    }

    #[async_trait]
    impl StepRunner for Real {
        async fn run(
            &self,
            step: &Step,
            config: Value,
            cancel: &CancellationToken,
            started: &(dyn Fn(&str) + Send + Sync),
        ) -> StepOutcome {
            let n = {
                let mut c = self.count.lock().unwrap();
                *c += 1;
                *c
            };
            let id = format!("run-{n}");
            let run_dir = self.root.join(format!("runs/{id}"));
            std::fs::create_dir_all(&run_dir).unwrap();
            let task = crate::jobs::task_type(&step.kind).unwrap();
            let full = task_config(&step.kind, &step.id, &self.root, &run_dir, &config).unwrap();
            self.core
                .runs
                .create(studio_core::NewRun {
                    id: &id,
                    project_id: &self.project_id,
                    kind: &step.kind,
                    name: &step.id,
                    config: &config,
                    run_dir: run_dir.to_str().unwrap(),
                    resumed_from: None,
                })
                .await
                .unwrap();
            let token = CancellationToken::new();
            tokio::spawn(crate::jobs::drive(
                self.core.clone(),
                self.pool.clone(),
                self.spec.clone(),
                id.clone(),
                task,
                full,
                token.clone(),
                || {},
            ));
            started(&id);
            wait_for_run(&self.core, &id, cancel, || token.cancel()).await
        }
    }

    #[tokio::test]
    #[ignore = "needs torch: see the doc comment"]
    async fn a_real_workflow_trains_then_evaluates_the_model_it_made() {
        let python = PathBuf::from(std::env::var("ML_STUDIO_TEST_TRAIN_PYTHON").unwrap());
        let runtime = PathBuf::from(std::env::var("ML_STUDIO_TEST_RUNTIME").unwrap());
        let data = std::env::var("ML_STUDIO_TEST_TRAIN_DATA").unwrap();
        // The project and the dataset are both in the home folder, which the sandbox hides: the dataset is outside the
        // project and reachable only because it is mounted.
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let dir = tempfile::Builder::new()
            .prefix(".mlstudio-real-flow-")
            .tempdir_in(&home)
            .unwrap();
        let datasets_home = tempfile::Builder::new()
            .prefix(".mlstudio-real-flow-data-")
            .tempdir_in(&home)
            .unwrap();
        let local_faces = datasets_home.path().join("faces");
        copy_dir(Path::new(&data), &local_faces);
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let env_dir = dir.path();
        std::os::unix::fs::symlink(
            python.parent().unwrap().parent().unwrap(),
            env_dir.join(".venv"),
        )
        .unwrap();
        let pool = workers::WorkerPool::new(
            supervisor::Supervisor::new(supervisor::Config::default()),
            workers::PoolConfig::default(),
        );
        let mut spec = workers::WorkerSpec::new(
            workers::Role::Tasks,
            &project.id,
            dir.path(),
            &python,
            &runtime,
        );
        // The project is only files: a manifest naming the dataset where the AUTHOR keeps it, and the workflow as
        // YAML that uses the name. This computer keeps it elsewhere and mounts it there.
        std::fs::write(
            dir.path().join("mlstudio.yaml"),
            "version: 1\nname: Faces\ndatasets:\n  faces: /authors/machine/faces\n",
        )
        .unwrap();
        let root = PathBuf::from(&project.root_path);
        assert_eq!(
            crate::mounts::effective(&core, &project.id, &root)
                .await
                .unwrap_err()
                .code,
            studio_core::ErrorCode::Untrusted,
            "a place outside the project needs approval"
        );
        let fingerprint = crate::manifest::load(&root)
            .unwrap()
            .unwrap()
            .grants()
            .fingerprint();
        crate::manifest::approve(&core, &project.id, &root, &fingerprint)
            .await
            .unwrap();
        crate::mounts::mount_with(
            &core,
            &project.id,
            &local_faces.display().to_string(),
            Some("faces"),
        )
        .await
        .unwrap();
        spec.sandbox = Some(
            crate::access::policy_for(
                &core,
                &project.id,
                &root,
                workers::Role::Tasks,
                Some(&root.join(".venv/bin/python")),
            )
            .await
            .unwrap(),
        );
        std::fs::create_dir_all(dir.path().join("workflows")).unwrap();
        std::fs::write(
            dir.path().join("workflows/pipeline.yaml"),
            "# train, then look at what it made\nsteps:\n  train:\n    kind: train\n    with: {dataset: faces, model: simple_cnn, epochs: 1, batch_size: 8, image_size: 32, device: cpu}\n  check:\n    kind: evaluate\n    needs: [train]\n    with:\n      model: {from: train}\n      dataset: faces\n",
        )
        .unwrap();
        let listing = workflows::store::list(&dir.path().join("workflows"));
        assert!(listing.problems.is_empty(), "{:?}", listing.problems);
        let w = resolve_paths(
            &core,
            &project.id,
            listing.workflows.into_iter().next().unwrap(),
            dir.path(),
        )
        .await
        .unwrap();
        assert_eq!(
            w.steps[0].config["dataset"],
            std::fs::canonicalize(&local_faces)
                .unwrap()
                .display()
                .to_string(),
            "the author's path was replaced by this computer's mount"
        );
        assert!(
            !dir.path().join("data").exists(),
            "the dataset was not copied into the project"
        );
        preflight(&w, dir.path()).unwrap();
        let runner = Real {
            core: core.clone(),
            pool: pool.clone(),
            spec,
            root: dir.path().to_path_buf(),
            project_id: project.id.clone(),
            count: Mutex::new(0),
        };
        let state = workflows::execute(&w, &runner, &CancellationToken::new(), &|_| {}).await;
        assert_eq!(state.status, WorkflowStatus::Completed, "{state:?}");
        let model = state.steps[0].output.clone().unwrap();
        assert!(model.ends_with(".onnx") && Path::new(&model).is_file());
        let result = state.steps[1].output.clone().unwrap();
        assert!(
            result.ends_with("result.json") && Path::new(&result).is_file(),
            "{result}"
        );
        // The evaluation was given the path of the model training made.
        let run = core
            .runs
            .get(state.steps[1].run_id.as_ref().unwrap())
            .await
            .unwrap();
        assert_eq!(
            run.config["model"],
            json!(model),
            "the run records the model it really used"
        );
        pool.shutdown().await;
    }
}
