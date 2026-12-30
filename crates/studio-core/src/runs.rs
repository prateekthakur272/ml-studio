//! The runs of a project (training, evaluation, conversion): what was asked, how it went and what it scored. The record
//! belongs to the project, so it travels with it: `<project>/runs/<run id>/run.json`, with `metrics.jsonl` (a row per
//! epoch) beside it once the run is over. What the task makes while it goes is the app's, in its own folder
//! (`<app>/runs/<project id>/<run id>/`): the metrics as they are written, `output.jsonl` (the end of its output, one
//! JSON string per line) and the files it made (checkpoints, results), which can be large. The model a run makes goes
//! into the project's `artifacts/models`.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

use crate::error::{AppError, ErrorCode, Result};
use crate::files::{self, now, Problem};
use crate::project_files::ProjectFiles;

const LOG_TAIL_BYTES: usize = 16 * 1024;
pub const RUNNING: &str = "running";
pub const COMPLETED: &str = "completed";
pub const FAILED: &str = "failed";
pub const CANCELLED: &str = "cancelled";
/// The app closed while it was going.
pub const INTERRUPTED: &str = "interrupted";

pub const RECORD: &str = "run.json";
pub const METRICS: &str = "metrics.jsonl";
pub const LOG: &str = "output.jsonl";

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Run {
    pub id: String,
    pub project_id: String,
    /// `train`, `evaluate`, `convert` (to ONNX), `load` (a pickled file into SafeTensors) or `weights` (a weights file made
    /// into a runnable ONNX model).
    pub kind: String,
    pub name: String,
    /// `running`, `completed`, `failed` or `cancelled`.
    pub status: String,
    pub config: Value,
    /// One object per epoch (or step): `{epoch, train_loss, val_acc, ...}`.
    pub metrics: Value,
    /// Facts the finished task reported (result numbers, paths).
    pub details: Value,
    pub log_tail: String,
    pub run_dir: String,
    pub output: Option<String>,
    pub error: Option<String>,
    pub progress: f64,
    pub resumed_from: Option<String>,
    #[ts(type = "number")]
    pub created_at: i64,
    #[ts(type = "number | null")]
    pub finished_at: Option<i64>,
}

/// The end of a run's output, from its `output.jsonl`: each line is one JSON string, a line of the run's output.
fn log_tail(path: &Path) -> String {
    files::tail_lines(path, LOG_TAIL_BYTES)
        .iter()
        .filter_map(|line| serde_json::from_str::<String>(line).ok())
        .map(|line| format!("{line}\n"))
        .collect()
}

/// What is in `run.json`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Record {
    version: u32,
    id: String,
    kind: String,
    name: String,
    status: String,
    #[serde(default)]
    config: Value,
    #[serde(default)]
    details: Value,
    #[serde(default)]
    output: Option<String>,
    #[serde(default)]
    error: Option<String>,
    #[serde(default)]
    progress: f64,
    #[serde(default)]
    resumed_from: Option<String>,
    created_at: i64,
    #[serde(default)]
    finished_at: Option<i64>,
}

/// What it takes to record a new run. Its work folder is `<app>/runs/<project id>/<id>/`.
pub struct NewRun<'a> {
    pub id: &'a str,
    pub project_id: &'a str,
    pub kind: &'a str,
    pub name: &'a str,
    pub config: &'a Value,
    pub resumed_from: Option<&'a str>,
}

/// Run records of a project that cannot be read.
pub(crate) async fn check(files: &ProjectFiles, project_id: &str) -> Vec<Problem> {
    let Ok(root) = files.root_of(project_id).await else {
        return vec![];
    };
    let mut out = vec![];
    for folder in files::subdirs(&ProjectFiles::records_dir(&root)) {
        let path = folder.join(RECORD);
        if path.is_file() {
            if let Err(error) = files::read_json::<Record>(&path) {
                out.push(Problem {
                    path: path.to_string_lossy().to_string(),
                    message: error.details.unwrap_or(error.message),
                });
            }
        }
    }
    out
}

#[derive(Clone)]
pub struct Runs {
    files: ProjectFiles,
}

impl Runs {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    /// The work folder of a run: where the task is told to write what it makes.
    pub fn folder(&self, project_id: &str, run_id: &str) -> PathBuf {
        self.files.run_folder(project_id, run_id)
    }

    /// The folder of a run's record, in the project.
    fn record_dir(root: &Path, id: &str) -> PathBuf {
        ProjectFiles::records_dir(root).join(id)
    }

    fn record_path(root: &Path, id: &str) -> PathBuf {
        Self::record_dir(root, id).join(RECORD)
    }

    /// The metrics of a run: the project's copy once the run is over, else what the task is writing now.
    fn metrics_path(&self, project_id: &str, root: &Path, id: &str) -> PathBuf {
        let kept = Self::record_dir(root, id).join(METRICS);
        if kept.is_file() {
            kept
        } else {
            self.folder(project_id, id).join(METRICS)
        }
    }

    /// Keeps the task's metrics with the record, when a run is over.
    fn publish_metrics(&self, project_id: &str, root: &Path, id: &str) {
        let from = self.folder(project_id, id).join(METRICS);
        if from.is_file() {
            let _ = std::fs::copy(&from, Self::record_dir(root, id).join(METRICS));
        }
    }

    fn assemble(&self, project_id: &str, root: &Path, record: Record) -> Run {
        let folder = self.folder(project_id, &record.id);
        let metrics: Vec<Value> =
            std::fs::read_to_string(self.metrics_path(project_id, root, &record.id))
                .unwrap_or_default()
                .lines()
                .filter_map(|line| serde_json::from_str(line).ok())
                .collect();
        Run {
            id: record.id,
            project_id: project_id.to_string(),
            kind: record.kind,
            name: record.name,
            status: record.status,
            config: record.config,
            metrics: Value::Array(metrics),
            details: record.details,
            log_tail: log_tail(&folder.join(LOG)),
            run_dir: folder.to_string_lossy().to_string(),
            output: record.output.map(|o| files::load_path(root, &o)),
            error: record.error,
            progress: record.progress,
            resumed_from: record.resumed_from,
            created_at: record.created_at,
            finished_at: record.finished_at,
        }
    }

    /// The project a run belongs to, and its folder.
    async fn locate(&self, id: &str) -> Result<(String, PathBuf)> {
        if !files::safe_id(id) {
            return Err(AppError::not_found("That run does not exist."));
        }
        self.files
            .project_of_record(id, RECORD, false)
            .await
            .ok_or_else(|| AppError::not_found("That run does not exist."))
    }

    pub async fn create(&self, new: NewRun<'_>) -> Result<Run> {
        if !matches!(
            new.kind,
            "train" | "evaluate" | "convert" | "load" | "weights"
        ) {
            return Err(AppError::invalid(
                "A run is a train, evaluate, convert, load or weights run.",
            ));
        }
        let name = new.name.trim();
        if name.is_empty() || name.len() > 120 || name.contains('\n') {
            return Err(AppError::invalid(
                "A run name is 1 to 120 characters on one line.",
            ));
        }
        if !files::safe_id(new.id) {
            return Err(AppError::invalid("A run id is letters, digits, - or _."));
        }
        let root = self.files.root_of(new.project_id).await?;
        let _guard = self.files.guard().await;
        let path = Self::record_path(&root, new.id);
        if path.exists() {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "A run with that id exists.",
            ));
        }
        let record = Record {
            version: 1,
            id: new.id.to_string(),
            kind: new.kind.to_string(),
            name: name.to_string(),
            status: RUNNING.into(),
            config: new.config.clone(),
            details: Value::Null,
            output: None,
            error: None,
            progress: 0.0,
            resumed_from: new.resumed_from.map(String::from),
            created_at: now(),
            finished_at: None,
        };
        files::write_json(&path, &record)?;
        // The task's own folder, in the app, is there from the start.
        let _ = std::fs::create_dir_all(self.folder(new.project_id, new.id));
        Ok(self.assemble(new.project_id, &root, record))
    }

    pub async fn get(&self, id: &str) -> Result<Run> {
        let (project_id, root) = self.locate(id).await?;
        let record = files::read_json::<Record>(&Self::record_path(&root, id))?
            .ok_or_else(|| AppError::not_found("That run does not exist."))?;
        Ok(self.assemble(&project_id, &root, record))
    }

    fn records(root: &Path) -> Vec<Record> {
        let mut out = vec![];
        for folder in files::subdirs(&ProjectFiles::records_dir(root)) {
            let path = folder.join(RECORD);
            if !path.is_file() {
                continue;
            }
            match files::read_json::<Record>(&path) {
                Ok(Some(record)) => out.push(record),
                Ok(None) => {}
                Err(error) => tracing::warn!(%error, "a run record was skipped"),
            }
        }
        out
    }

    /// Newest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<Run>> {
        let root = self.files.root_of(project_id).await?;
        self.files.adopt_history(project_id, &root);
        let mut records = Self::records(&root);
        records.sort_by(|a, b| b.created_at.cmp(&a.created_at).then(a.id.cmp(&b.id)));
        Ok(records
            .into_iter()
            .map(|r| self.assemble(project_id, &root, r))
            .collect())
    }

    /// Changes a record; `change` returns whether anything was changed.
    async fn edit(&self, id: &str, change: impl FnOnce(&mut Record) -> bool) -> Result<bool> {
        let (_, root) = self.locate(id).await?;
        let _guard = self.files.guard().await;
        let path = Self::record_path(&root, id);
        let mut record = files::read_json::<Record>(&path)?
            .ok_or_else(|| AppError::not_found("That run does not exist."))?;
        if !change(&mut record) {
            return Ok(false);
        }
        files::write_json(&path, &record)?;
        Ok(true)
    }

    pub async fn set_progress(&self, id: &str, progress: f64) -> Result<()> {
        self.edit(id, |r| {
            if r.status != RUNNING {
                return false;
            }
            r.progress = progress.clamp(0.0, 1.0);
            true
        })
        .await?;
        Ok(())
    }

    /// Adds a log line; only the end of the output is kept.
    pub async fn append_log(&self, id: &str, line: &str) -> Result<()> {
        let (project_id, _) = self.locate(id).await?;
        let path = self.folder(&project_id, id).join(LOG);
        let _guard = self.files.guard().await;
        files::append_line(&path, &serde_json::to_string(line)?)?;
        let size = std::fs::metadata(&path)
            .map(|m| m.len() as usize)
            .unwrap_or(0);
        if size > LOG_TAIL_BYTES * 4 {
            let mut kept = files::tail_lines(&path, LOG_TAIL_BYTES).join("\n");
            kept.push('\n');
            files::write_atomic(&path, kept.as_bytes())?;
        }
        Ok(())
    }

    /// Ends a run. Only a running run can end, so the first ending wins (a cancel racing a failure).
    pub async fn finish(
        &self,
        id: &str,
        status: &str,
        output: Option<&str>,
        error: Option<&str>,
        details: &Value,
    ) -> Result<bool> {
        if status == RUNNING {
            return Err(AppError::invalid("A finished run is not running."));
        }
        let (project_id, root) = self.locate(id).await?;
        let stored_output = output.map(|o| files::store_path(&root, o));
        let ended = self
            .edit(id, |r| {
                if r.status != RUNNING {
                    return false;
                }
                r.status = status.to_string();
                r.output = stored_output;
                r.error = error.map(String::from);
                r.details = details.clone();
                r.finished_at = Some(now());
                if status == COMPLETED {
                    r.progress = 1.0;
                }
                true
            })
            .await?;
        if ended {
            self.publish_metrics(&project_id, &root, id);
        }
        Ok(ended)
    }

    /// At start, runs left "running" by a previous app session have no process any more.
    pub async fn fail_interrupted(&self) -> Result<u64> {
        let mut total = 0;
        let _guard = self.files.guard().await;
        for (project_id, root) in self.files.all().await? {
            self.files.adopt_history(&project_id, &root);
            for mut record in Self::records(&root) {
                if record.status != RUNNING {
                    continue;
                }
                record.status = INTERRUPTED.into();
                record.error = Some("The app closed while this run was going.".into());
                record.finished_at = Some(now());
                files::write_json(&Self::record_path(&root, &record.id), &record)?;
                self.publish_metrics(&project_id, &root, &record.id);
                total += 1;
            }
        }
        Ok(total)
    }

    /// Removes the run: its record in the project and its work folder in the app, with the output and everything the
    /// task made there (the model it made in the project is not touched).
    pub async fn delete(&self, id: &str) -> Result<()> {
        let run = self.get(id).await?;
        if run.status == RUNNING {
            return Err(AppError::invalid("Cancel the run before deleting it."));
        }
        let (project_id, root) = self.locate(id).await?;
        let _guard = self.files.guard().await;
        let _ = std::fs::remove_dir_all(self.folder(&project_id, id));
        let _ = std::fs::remove_dir_all(Self::record_dir(&root, id));
        Ok(())
    }
}
