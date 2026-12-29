//! Records of workflow runs. The definition and the step states are JSON the workflows crate owns.

use serde::Serialize;
use serde_json::Value;
use sqlx::FromRow;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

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

#[derive(FromRow)]
struct Row {
    id: String,
    project_id: String,
    workflow_name: String,
    status: String,
    definition: String,
    state: String,
    created_at: i64,
    finished_at: Option<i64>,
}

impl From<Row> for WorkflowRun {
    fn from(r: Row) -> Self {
        WorkflowRun {
            id: r.id,
            project_id: r.project_id,
            workflow_name: r.workflow_name,
            status: r.status,
            definition: serde_json::from_str(&r.definition).unwrap_or(Value::Null),
            state: serde_json::from_str(&r.state).unwrap_or(Value::Null),
            created_at: r.created_at,
            finished_at: r.finished_at,
        }
    }
}

const COLUMNS: &str =
    "id, project_id, workflow_name, status, definition, state, created_at, finished_at";

#[derive(Clone)]
pub struct WorkflowRuns {
    db: Db,
}

impl WorkflowRuns {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn create(
        &self,
        id: &str,
        project_id: &str,
        name: &str,
        definition: &Value,
        state: &Value,
    ) -> Result<WorkflowRun> {
        let saved = sqlx::query(
            "INSERT INTO workflow_runs (id, project_id, workflow_name, status, definition, state, created_at) \
             VALUES (?, ?, ?, 'running', ?, ?, ?)",
        )
        .bind(id)
        .bind(project_id)
        .bind(name)
        .bind(definition.to_string())
        .bind(state.to_string())
        .bind(now())
        .execute(&self.db.pool)
        .await;
        match saved {
            Ok(_) => self.get(id).await,
            Err(sqlx::Error::Database(e)) if e.is_foreign_key_violation() => {
                Err(AppError::not_found("That project is not in the list."))
            }
            Err(e) => Err(e.into()),
        }
    }

    pub async fn get(&self, id: &str) -> Result<WorkflowRun> {
        let row: Option<Row> =
            sqlx::query_as(&format!("SELECT {COLUMNS} FROM workflow_runs WHERE id = ?"))
                .bind(id)
                .fetch_optional(&self.db.pool)
                .await?;
        row.map(WorkflowRun::from)
            .ok_or_else(|| AppError::not_found("That workflow run does not exist."))
    }

    /// Newest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<WorkflowRun>> {
        let rows: Vec<Row> = sqlx::query_as(&format!(
            "SELECT {COLUMNS} FROM workflow_runs WHERE project_id = ? ORDER BY created_at DESC, id"
        ))
        .bind(project_id)
        .fetch_all(&self.db.pool)
        .await?;
        Ok(rows.into_iter().map(WorkflowRun::from).collect())
    }

    /// Stores the latest state. A finished run (status other than `running`) is not changed again.
    pub async fn update(&self, id: &str, status: &str, state: &Value) -> Result<()> {
        sqlx::query(
            "UPDATE workflow_runs SET status = ?, state = ?, \
             finished_at = CASE WHEN ? = 'running' THEN NULL ELSE ? END WHERE id = ? AND status = 'running'",
        )
        .bind(status)
        .bind(state.to_string())
        .bind(status)
        .bind(now())
        .bind(id)
        .execute(&self.db.pool)
        .await?;
        Ok(())
    }

    /// At start, workflows left running by a closed app have nothing driving them any more.
    pub async fn fail_interrupted(&self) -> Result<u64> {
        let done = sqlx::query(
            "UPDATE workflow_runs SET status = 'failed', finished_at = ? WHERE status = 'running'",
        )
        .bind(now())
        .execute(&self.db.pool)
        .await?;
        Ok(done.rows_affected())
    }
}
