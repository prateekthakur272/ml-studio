//! The datasets a project has mounted on this computer: a name and the path where the data is (see migration 0010).

use serde::Serialize;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct DatasetMount {
    pub name: String,
    pub path: String,
    #[ts(type = "number")]
    pub mounted_at: i64,
}

/// A mount name: what a workflow or a run says instead of a path.
pub fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 40
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

#[derive(Clone)]
pub struct DatasetMounts {
    db: Db,
}

impl DatasetMounts {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Mounts `path` (a full path, resolved by the caller) as `name`. A name that is already mounted points to the
    /// new path afterwards (mounting again is how a dataset is moved).
    pub async fn mount(&self, project_id: &str, name: &str, path: &str) -> Result<()> {
        if !valid_name(name) {
            return Err(AppError::invalid(
                "A dataset name is 1 to 40 letters, digits, - or _.",
            ));
        }
        if path.is_empty()
            || path.contains('\0')
            || !path.starts_with('/') && !path.chars().nth(1).is_some_and(|c| c == ':')
        {
            return Err(AppError::invalid("A dataset is mounted by its full path."));
        }
        let saved = sqlx::query(
            "INSERT INTO dataset_mounts (project_id, name, path, mounted_at) VALUES (?, ?, ?, ?) \
             ON CONFLICT(project_id, name) DO UPDATE SET path = excluded.path, mounted_at = excluded.mounted_at",
        )
        .bind(project_id)
        .bind(name)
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

    /// By name.
    pub async fn list(&self, project_id: &str) -> Result<Vec<DatasetMount>> {
        let rows: Vec<(String, String, i64)> =
            sqlx::query_as("SELECT name, path, mounted_at FROM dataset_mounts WHERE project_id = ? ORDER BY name COLLATE NOCASE")
                .bind(project_id)
                .fetch_all(&self.db.pool)
                .await?;
        Ok(rows
            .into_iter()
            .map(|(name, path, mounted_at)| DatasetMount {
                name,
                path,
                mounted_at,
            })
            .collect())
    }

    pub async fn unmount(&self, project_id: &str, name: &str) -> Result<()> {
        sqlx::query("DELETE FROM dataset_mounts WHERE project_id = ? AND name = ?")
            .bind(project_id)
            .bind(name)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
