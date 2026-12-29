//! The runs of a project (training, evaluation, conversion): what was asked, how it went and what it made.
//! This is the app's own experiment record. A run's files (checkpoints, metrics.jsonl) stay in its folder.

use serde::{Deserialize, Serialize};
use serde_json::Value;
use sqlx::FromRow;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

const LOG_TAIL_BYTES: usize = 16 * 1024;
pub const RUNNING: &str = "running";
pub const COMPLETED: &str = "completed";
pub const FAILED: &str = "failed";
pub const CANCELLED: &str = "cancelled";

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Run {
    pub id: String,
    pub project_id: String,
    /// `train`, `evaluate`, `convert` (to ONNX) or `load` (a pickled file into SafeTensors).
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

#[derive(FromRow)]
struct Row {
    id: String,
    project_id: String,
    kind: String,
    name: String,
    status: String,
    config: String,
    metrics: String,
    details: String,
    log_tail: String,
    run_dir: String,
    output: Option<String>,
    error: Option<String>,
    progress: f64,
    resumed_from: Option<String>,
    created_at: i64,
    finished_at: Option<i64>,
}

impl From<Row> for Run {
    fn from(r: Row) -> Self {
        Run {
            id: r.id,
            project_id: r.project_id,
            kind: r.kind,
            name: r.name,
            status: r.status,
            config: serde_json::from_str(&r.config).unwrap_or(Value::Null),
            metrics: serde_json::from_str(&r.metrics).unwrap_or(Value::Array(vec![])),
            details: serde_json::from_str(&r.details).unwrap_or(Value::Null),
            log_tail: r.log_tail,
            run_dir: r.run_dir,
            output: r.output,
            error: r.error,
            progress: r.progress,
            resumed_from: r.resumed_from,
            created_at: r.created_at,
            finished_at: r.finished_at,
        }
    }
}

/// What it takes to record a new run.
pub struct NewRun<'a> {
    pub id: &'a str,
    pub project_id: &'a str,
    pub kind: &'a str,
    pub name: &'a str,
    pub config: &'a Value,
    pub run_dir: &'a str,
    pub resumed_from: Option<&'a str>,
}

#[derive(Clone)]
pub struct Runs {
    db: Db,
}

const COLUMNS: &str =
    "id, project_id, kind, name, status, config, metrics, details, log_tail, run_dir, \
                       output, error, progress, resumed_from, created_at, finished_at";

impl Runs {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn create(&self, new: NewRun<'_>) -> Result<Run> {
        if !matches!(new.kind, "train" | "evaluate" | "convert" | "load") {
            return Err(AppError::invalid(
                "A run is a train, evaluate, convert or load run.",
            ));
        }
        let name = new.name.trim();
        if name.is_empty() || name.len() > 120 || name.contains('\n') {
            return Err(AppError::invalid(
                "A run name is 1 to 120 characters on one line.",
            ));
        }
        let saved = sqlx::query(
            "INSERT INTO runs (id, project_id, kind, name, status, config, run_dir, resumed_from, created_at) \
             VALUES (?, ?, ?, ?, 'running', ?, ?, ?, ?)",
        )
        .bind(new.id)
        .bind(new.project_id)
        .bind(new.kind)
        .bind(name)
        .bind(new.config.to_string())
        .bind(new.run_dir)
        .bind(new.resumed_from)
        .bind(now())
        .execute(&self.db.pool)
        .await;
        match saved {
            Ok(_) => self.get(new.id).await,
            Err(sqlx::Error::Database(e)) if e.is_foreign_key_violation() => {
                Err(AppError::not_found("That project is not in the list."))
            }
            Err(e) => Err(e.into()),
        }
    }

    pub async fn get(&self, id: &str) -> Result<Run> {
        let row: Option<Row> = sqlx::query_as(&format!("SELECT {COLUMNS} FROM runs WHERE id = ?"))
            .bind(id)
            .fetch_optional(&self.db.pool)
            .await?;
        row.map(Run::from)
            .ok_or_else(|| AppError::not_found("That run does not exist."))
    }

    /// Newest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<Run>> {
        let rows: Vec<Row> = sqlx::query_as(&format!(
            "SELECT {COLUMNS} FROM runs WHERE project_id = ? ORDER BY created_at DESC, id"
        ))
        .bind(project_id)
        .fetch_all(&self.db.pool)
        .await?;
        Ok(rows.into_iter().map(Run::from).collect())
    }

    /// Appends one metrics row (atomic in the database, so concurrent events keep their order).
    pub async fn append_metric(&self, id: &str, row: &Value) -> Result<()> {
        sqlx::query("UPDATE runs SET metrics = json_insert(metrics, '$[#]', json(?)) WHERE id = ?")
            .bind(row.to_string())
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }

    pub async fn set_progress(&self, id: &str, progress: f64) -> Result<()> {
        sqlx::query("UPDATE runs SET progress = ? WHERE id = ? AND status = 'running'")
            .bind(progress.clamp(0.0, 1.0))
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }

    /// Adds a log line; only the last 16 KiB are kept in the database.
    pub async fn append_log(&self, id: &str, line: &str) -> Result<()> {
        let run = self.get(id).await?;
        let mut text = run.log_tail;
        text.push_str(line);
        text.push('\n');
        if text.len() > LOG_TAIL_BYTES {
            let mut cut = text.len() - LOG_TAIL_BYTES;
            while !text.is_char_boundary(cut) {
                cut += 1;
            }
            text = text[cut..].to_string();
        }
        sqlx::query("UPDATE runs SET log_tail = ? WHERE id = ?")
            .bind(text)
            .bind(id)
            .execute(&self.db.pool)
            .await?;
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
        let done = sqlx::query(
            "UPDATE runs SET status = ?, output = ?, error = ?, details = ?, finished_at = ?, \
             progress = CASE WHEN ? = 'completed' THEN 1 ELSE progress END \
             WHERE id = ? AND status = 'running'",
        )
        .bind(status)
        .bind(output)
        .bind(error)
        .bind(details.to_string())
        .bind(now())
        .bind(status)
        .bind(id)
        .execute(&self.db.pool)
        .await?;
        Ok(done.rows_affected() == 1)
    }

    /// At start, runs left "running" by a previous app session have no process any more.
    pub async fn fail_interrupted(&self) -> Result<u64> {
        let done = sqlx::query(
            "UPDATE runs SET status = 'failed', error = 'The app closed while this run was going.', finished_at = ? \
             WHERE status = 'running'",
        )
        .bind(now())
        .execute(&self.db.pool)
        .await?;
        Ok(done.rows_affected())
    }

    /// A project's run folders moved from `old` to `new` (the layout changed): the stored paths follow.
    /// Only paths that start with `old` followed by a separator are changed.
    pub async fn rebase_paths(&self, project_id: &str, old: &str, new: &str) -> Result<u64> {
        let prefix = format!("{}/", old.trim_end_matches('/'));
        let target = format!("{}/", new.trim_end_matches('/'));
        let mut changed = 0;
        for column in ["run_dir", "output"] {
            let sql = format!(
                "UPDATE runs SET {column} = ? || substr({column}, length(?) + 1) \
                 WHERE project_id = ? AND substr({column}, 1, length(?)) = ?"
            );
            changed += sqlx::query(&sql)
                .bind(&target)
                .bind(&prefix)
                .bind(project_id)
                .bind(&prefix)
                .bind(&prefix)
                .execute(&self.db.pool)
                .await?
                .rows_affected();
        }
        Ok(changed)
    }

    pub async fn delete(&self, id: &str) -> Result<()> {
        let run = self.get(id).await?;
        if run.status == RUNNING {
            return Err(AppError::invalid("Cancel the run before deleting it."));
        }
        sqlx::query("DELETE FROM runs WHERE id = ?")
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
