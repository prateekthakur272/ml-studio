//! Workspace state per project (panel sizes, open panels): the UI owns the
//! shape, the backend stores it as an opaque, size-limited JSON document.

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

const MAX_BYTES: usize = 256 * 1024;

#[derive(Clone)]
pub struct Workspaces {
    db: Db,
}

impl Workspaces {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn load(&self, project_id: &str) -> Result<Option<String>> {
        let found: Option<(String,)> =
            sqlx::query_as("SELECT layout_json FROM workspaces WHERE project_id = ?")
                .bind(project_id)
                .fetch_optional(&self.db.pool)
                .await?;
        Ok(found.map(|(json,)| json))
    }

    pub async fn save(&self, project_id: &str, layout_json: &str) -> Result<()> {
        if layout_json.len() > MAX_BYTES {
            return Err(AppError::invalid("The workspace state is too large."));
        }
        serde_json::from_str::<serde_json::Value>(layout_json)
            .map_err(|_| AppError::invalid("The workspace state is not valid JSON."))?;
        let saved = sqlx::query(
            "INSERT INTO workspaces (project_id, layout_json, updated_at) VALUES (?, ?, ?) \
             ON CONFLICT(project_id) DO UPDATE SET layout_json = excluded.layout_json, updated_at = excluded.updated_at",
        )
        .bind(project_id)
        .bind(layout_json)
        .bind(now())
        .execute(&self.db.pool)
        .await;
        match saved {
            Ok(_) => Ok(()),
            Err(sqlx::Error::Database(e)) if e.is_foreign_key_violation() => {
                Err(AppError::not_found("That project is not in the list."))
            }
            Err(e) => Err(e.into()),
        }
    }
}
