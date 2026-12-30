//! Records of workflow runs, in the project (they are its history and travel with it), one folder each:
//! `<project>/runs/workflows/<id>/run.json`. The definition and the step states are data the workflows crate owns.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

use crate::error::{AppError, ErrorCode, Result};
use crate::files::{self, now, Problem};
use crate::project_files::ProjectFiles;

const RECORD: &str = "run.json";

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct WorkflowRun {
    pub id: String,
    pub project_id: String,
    pub workflow_name: String,
    /// `running`, `completed`, `failed` or `cancelled`.
    pub status: String,
    #[ts(type = "Record<string, unknown>")]
    pub definition: Value,
    #[ts(type = "Record<string, unknown>")]
    pub state: Value,
    #[ts(type = "number")]
    pub created_at: i64,
    #[ts(type = "number | null")]
    pub finished_at: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Record {
    version: u32,
    id: String,
    workflow_name: String,
    status: String,
    #[serde(default)]
    definition: Value,
    #[serde(default)]
    state: Value,
    created_at: i64,
    #[serde(default)]
    finished_at: Option<i64>,
}

fn folder(root: &Path) -> PathBuf {
    ProjectFiles::records_dir(root).join("workflows")
}

fn record_path(root: &Path, id: &str) -> PathBuf {
    folder(root).join(id).join(RECORD)
}

fn assemble(project_id: &str, r: Record) -> WorkflowRun {
    WorkflowRun {
        id: r.id,
        project_id: project_id.to_string(),
        workflow_name: r.workflow_name,
        status: r.status,
        definition: r.definition,
        state: r.state,
        created_at: r.created_at,
        finished_at: r.finished_at,
    }
}

fn records(root: &Path) -> Vec<Record> {
    let mut out = vec![];
    for dir in files::subdirs(&folder(root)) {
        let path = dir.join(RECORD);
        if !path.is_file() {
            continue;
        }
        match files::read_json::<Record>(&path) {
            Ok(Some(record)) => out.push(record),
            Ok(None) => {}
            Err(error) => tracing::warn!(%error, "a workflow run record was skipped"),
        }
    }
    out
}

/// Workflow run records of a project that cannot be read.
pub(crate) async fn check(files: &ProjectFiles, project_id: &str) -> Vec<Problem> {
    let Ok(root) = files.root_of(project_id).await else {
        return vec![];
    };
    let mut out = vec![];
    for dir in files::subdirs(&folder(&root)) {
        let path = dir.join(RECORD);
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
pub struct WorkflowRuns {
    files: ProjectFiles,
}

impl WorkflowRuns {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    /// The project folder a workflow run belongs to.
    async fn locate(&self, id: &str) -> Result<PathBuf> {
        let gone = || AppError::not_found("That workflow run does not exist.");
        if !files::safe_id(id) {
            return Err(gone());
        }
        self.files
            .project_of_record(id, RECORD, true)
            .await
            .map(|(_, root)| root)
            .ok_or_else(gone)
    }

    pub async fn create(
        &self,
        id: &str,
        project_id: &str,
        name: &str,
        definition: &Value,
        state: &Value,
    ) -> Result<WorkflowRun> {
        if !files::safe_id(id) {
            return Err(AppError::invalid("A run id is letters, digits, - or _."));
        }
        let root = self.files.root_of(project_id).await?;
        let _guard = self.files.guard().await;
        let path = record_path(&root, id);
        if path.exists() {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "A workflow run with that id exists.",
            ));
        }
        let record = Record {
            version: 1,
            id: id.to_string(),
            workflow_name: name.to_string(),
            status: "running".into(),
            definition: definition.clone(),
            state: state.clone(),
            created_at: now(),
            finished_at: None,
        };
        files::write_json(&path, &record)?;
        Ok(assemble(project_id, record))
    }

    pub async fn get(&self, id: &str) -> Result<WorkflowRun> {
        let root = self.locate(id).await?;
        let project_id = crate::project_files::project_id(&root);
        let record = files::read_json::<Record>(&record_path(&root, id))?
            .ok_or_else(|| AppError::not_found("That workflow run does not exist."))?;
        Ok(assemble(&project_id, record))
    }

    /// Newest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<WorkflowRun>> {
        let root = self.files.root_of(project_id).await?;
        self.files.adopt_history(project_id, &root);
        let mut all = records(&root);
        all.sort_by(|a, b| b.created_at.cmp(&a.created_at).then(a.id.cmp(&b.id)));
        Ok(all.into_iter().map(|r| assemble(project_id, r)).collect())
    }

    /// Stores the latest state. A finished run (status other than `running`) is not changed again.
    pub async fn update(&self, id: &str, status: &str, state: &Value) -> Result<()> {
        let root = self.locate(id).await?;
        let _guard = self.files.guard().await;
        let path = record_path(&root, id);
        let Some(mut record) = files::read_json::<Record>(&path)? else {
            return Ok(());
        };
        if record.status != "running" {
            return Ok(());
        }
        record.status = status.to_string();
        record.state = state.clone();
        record.finished_at = (status != "running").then(now);
        files::write_json(&path, &record)
    }

    /// At start, workflows left running by a closed app have nothing driving them any more.
    pub async fn fail_interrupted(&self) -> Result<u64> {
        let mut total = 0;
        let _guard = self.files.guard().await;
        for (project_id, root) in self.files.all().await? {
            self.files.adopt_history(&project_id, &root);
            for mut record in records(&root) {
                if record.status != "running" {
                    continue;
                }
                record.status = "failed".into();
                record.finished_at = Some(now());
                files::write_json(&record_path(&root, &record.id), &record)?;
                total += 1;
            }
        }
        Ok(total)
    }
}
