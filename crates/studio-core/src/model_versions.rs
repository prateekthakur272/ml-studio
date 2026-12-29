//! The model registry's records. Files are the `registry` crate's business; this keeps what is known about
//! each registered version: its stage, tags, notes, the run it came from and the numbers it had then.

use serde::Serialize;
use serde_json::Value;
use sqlx::FromRow;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

pub const STAGES: [&str; 4] = ["none", "staging", "production", "archived"];
const MAX_TAGS: usize = 10;

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ModelVersion {
    pub id: String,
    pub project_id: String,
    pub name: String,
    #[ts(type = "number")]
    pub version: i64,
    pub file_name: String,
    pub sha256: String,
    #[ts(type = "number")]
    pub size_bytes: i64,
    /// `none`, `staging`, `production` or `archived`. At most one version of a name is in production.
    pub stage: String,
    pub tags: Vec<String>,
    pub notes: String,
    pub source_run_id: Option<String>,
    /// The numbers the source run had when registered (the last metrics row), as they were.
    #[ts(type = "Record<string, unknown>")]
    pub metrics: Value,
    #[ts(type = "number")]
    pub created_at: i64,
}

#[derive(FromRow)]
struct Row {
    id: String,
    project_id: String,
    name: String,
    version: i64,
    file_name: String,
    sha256: String,
    size_bytes: i64,
    stage: String,
    tags: String,
    notes: String,
    source_run_id: Option<String>,
    metrics: String,
    created_at: i64,
}

impl From<Row> for ModelVersion {
    fn from(r: Row) -> Self {
        ModelVersion {
            id: r.id,
            project_id: r.project_id,
            name: r.name,
            version: r.version,
            file_name: r.file_name,
            sha256: r.sha256,
            size_bytes: r.size_bytes,
            stage: r.stage,
            tags: serde_json::from_str(&r.tags).unwrap_or_default(),
            notes: r.notes,
            source_run_id: r.source_run_id,
            metrics: serde_json::from_str(&r.metrics).unwrap_or(Value::Null),
            created_at: r.created_at,
        }
    }
}

pub struct NewVersion<'a> {
    pub id: &'a str,
    pub project_id: &'a str,
    pub name: &'a str,
    pub file_name: &'a str,
    pub sha256: &'a str,
    pub size_bytes: i64,
    pub tags: &'a [String],
    pub notes: &'a str,
    pub source_run_id: Option<&'a str>,
    pub metrics: &'a Value,
}

fn check_tags(tags: &[String]) -> Result<()> {
    let ok = |t: &String| {
        !t.is_empty()
            && t.len() <= 30
            && t.chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.'))
    };
    if tags.len() > MAX_TAGS || !tags.iter().all(ok) {
        return Err(AppError::invalid(
            "Tags are up to 10 words of letters, digits, - _ or . (30 characters at most).",
        ));
    }
    let mut seen = std::collections::HashSet::new();
    if !tags.iter().all(|t| seen.insert(t)) {
        return Err(AppError::invalid("A tag is given once."));
    }
    Ok(())
}

fn check_notes(notes: &str) -> Result<()> {
    if notes.len() > 4000 {
        return Err(AppError::invalid("Notes are at most 4000 characters."));
    }
    Ok(())
}

const COLUMNS: &str =
    "id, project_id, name, version, file_name, sha256, size_bytes, stage, tags, notes, \
                       source_run_id, metrics, created_at";

#[derive(Clone)]
pub struct ModelVersions {
    db: Db,
}

impl ModelVersions {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Records a new version of `name`, numbered by a counter that only goes up: a number is never given to
    /// two different files, also after its version was deleted.
    pub async fn create(&self, new: NewVersion<'_>) -> Result<ModelVersion> {
        check_tags(new.tags)?;
        check_notes(new.notes)?;
        let mut tx = self.db.pool.begin().await?;
        let counted: std::result::Result<(i64,), sqlx::Error> = sqlx::query_as(
            "INSERT INTO model_counters (project_id, name, last_version) VALUES (?, ?, 1) \
             ON CONFLICT(project_id, name) DO UPDATE SET last_version = last_version + 1 RETURNING last_version",
        )
        .bind(new.project_id)
        .bind(new.name)
        .fetch_one(&mut *tx)
        .await;
        let version = match counted {
            Ok((v,)) => v,
            Err(sqlx::Error::Database(e)) if e.is_foreign_key_violation() => {
                return Err(AppError::not_found("That project is not in the list."));
            }
            Err(e) => return Err(e.into()),
        };
        sqlx::query(
            "INSERT INTO model_versions \
             (id, project_id, name, version, file_name, sha256, size_bytes, tags, notes, source_run_id, metrics, created_at) \
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(new.id)
        .bind(new.project_id)
        .bind(new.name)
        .bind(version)
        .bind(new.file_name)
        .bind(new.sha256)
        .bind(new.size_bytes)
        .bind(serde_json::to_string(new.tags).unwrap_or_else(|_| "[]".into()))
        .bind(new.notes)
        .bind(new.source_run_id)
        .bind(new.metrics.to_string())
        .bind(now())
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;
        self.get(new.id).await
    }

    pub async fn get(&self, id: &str) -> Result<ModelVersion> {
        let row: Option<Row> = sqlx::query_as(&format!(
            "SELECT {COLUMNS} FROM model_versions WHERE id = ?"
        ))
        .bind(id)
        .fetch_optional(&self.db.pool)
        .await?;
        row.map(ModelVersion::from)
            .ok_or_else(|| AppError::not_found("That model version does not exist."))
    }

    /// By name, newest version first within a name.
    pub async fn list(&self, project_id: &str) -> Result<Vec<ModelVersion>> {
        let rows: Vec<Row> = sqlx::query_as(&format!(
            "SELECT {COLUMNS} FROM model_versions WHERE project_id = ? ORDER BY name COLLATE NOCASE, version DESC"
        ))
        .bind(project_id)
        .fetch_all(&self.db.pool)
        .await?;
        Ok(rows.into_iter().map(ModelVersion::from).collect())
    }

    /// Moves a version to a stage. Putting one in production archives the version that was there, in the same
    /// transaction, so there is never none-or-two in between.
    pub async fn set_stage(&self, id: &str, stage: &str) -> Result<ModelVersion> {
        if !STAGES.contains(&stage) {
            return Err(AppError::invalid(
                "A stage is none, staging, production or archived.",
            ));
        }
        let current = self.get(id).await?;
        let mut tx = self.db.pool.begin().await?;
        if stage == "production" {
            sqlx::query(
                "UPDATE model_versions SET stage = 'archived' \
                 WHERE project_id = ? AND name = ? AND stage = 'production' AND id <> ?",
            )
            .bind(&current.project_id)
            .bind(&current.name)
            .bind(id)
            .execute(&mut *tx)
            .await?;
        }
        sqlx::query("UPDATE model_versions SET stage = ? WHERE id = ?")
            .bind(stage)
            .bind(id)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        self.get(id).await
    }

    pub async fn update(&self, id: &str, tags: &[String], notes: &str) -> Result<ModelVersion> {
        check_tags(tags)?;
        check_notes(notes)?;
        let done = sqlx::query("UPDATE model_versions SET tags = ?, notes = ? WHERE id = ?")
            .bind(serde_json::to_string(tags).unwrap_or_else(|_| "[]".into()))
            .bind(notes)
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        if done.rows_affected() == 0 {
            return Err(AppError::not_found("That model version does not exist."));
        }
        self.get(id).await
    }

    /// A version in production is not deleted: promote another one (or archive it) first.
    pub async fn delete(&self, id: &str) -> Result<ModelVersion> {
        let version = self.get(id).await?;
        if version.stage == "production" {
            return Err(AppError::invalid(
                "This version is in production. Move another version to production, or archive this one, first.",
            ));
        }
        sqlx::query("DELETE FROM model_versions WHERE id = ?")
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        Ok(version)
    }
}
