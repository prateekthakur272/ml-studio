//! What a project may read outside its own folder, as allowed by the person (see migration 0009).

use serde::Serialize;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct AccessGrant {
    pub path: String,
    #[ts(type = "number")]
    pub granted_at: i64,
}

#[derive(Clone)]
pub struct AccessGrants {
    db: Db,
}

impl AccessGrants {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Allows the project to read `path` (a full path, already resolved by the caller; a folder includes what is
    /// inside it). Allowing something twice changes nothing.
    pub async fn add(&self, project_id: &str, path: &str) -> Result<()> {
        if path.is_empty()
            || path.contains('\0')
            || !path.starts_with('/') && !path.chars().nth(1).is_some_and(|c| c == ':')
        {
            return Err(AppError::invalid("A permission is given for a full path."));
        }
        let saved = sqlx::query(
            "INSERT INTO access_grants (project_id, path, granted_at) VALUES (?, ?, ?) ON CONFLICT(project_id, path) DO NOTHING",
        )
        .bind(project_id)
        .bind(path)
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

    /// Oldest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<AccessGrant>> {
        let rows: Vec<(String, i64)> =
            sqlx::query_as("SELECT path, granted_at FROM access_grants WHERE project_id = ? ORDER BY granted_at, path")
                .bind(project_id)
                .fetch_all(&self.db.pool)
                .await?;
        Ok(rows
            .into_iter()
            .map(|(path, granted_at)| AccessGrant { path, granted_at })
            .collect())
    }

    pub async fn remove(&self, project_id: &str, path: &str) -> Result<()> {
        sqlx::query("DELETE FROM access_grants WHERE project_id = ? AND path = ?")
            .bind(project_id)
            .bind(path)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
