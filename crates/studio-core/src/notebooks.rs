//! Which notebooks may run code. A notebook is trusted by the person, once, and what was trusted is its
//! exact content: a file changed by anything else (a git pull, another editor) must be trusted again.

use sha2::{Digest, Sha256};

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

#[derive(Clone)]
pub struct NotebookTrust {
    db: Db,
}

fn hash(content: &[u8]) -> String {
    Sha256::digest(content)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

impl NotebookTrust {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Trusts the notebook with this content (replacing what was trusted before for this path).
    pub async fn trust(&self, project_id: &str, path: &str, content: &[u8]) -> Result<()> {
        let saved = sqlx::query(
            "INSERT INTO notebook_trust (project_id, path, sha256, trusted_at) VALUES (?, ?, ?, ?) \
             ON CONFLICT(project_id, path) DO UPDATE SET sha256 = excluded.sha256, trusted_at = excluded.trusted_at",
        )
        .bind(project_id)
        .bind(path)
        .bind(hash(content))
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

    pub async fn is_trusted(&self, project_id: &str, path: &str, content: &[u8]) -> Result<bool> {
        let found: Option<(String,)> =
            sqlx::query_as("SELECT sha256 FROM notebook_trust WHERE project_id = ? AND path = ?")
                .bind(project_id)
                .bind(path)
                .fetch_optional(&self.db.pool)
                .await?;
        Ok(found.is_some_and(|(stored,)| stored == hash(content)))
    }

    /// Whether the notebook was trusted at all (with any content): a saved edit of a trusted notebook stays trusted.
    pub async fn was_trusted(&self, project_id: &str, path: &str) -> Result<bool> {
        let found: Option<(i64,)> =
            sqlx::query_as("SELECT 1 FROM notebook_trust WHERE project_id = ? AND path = ?")
                .bind(project_id)
                .bind(path)
                .fetch_optional(&self.db.pool)
                .await?;
        Ok(found.is_some())
    }

    pub async fn revoke(&self, project_id: &str, path: &str) -> Result<()> {
        sqlx::query("DELETE FROM notebook_trust WHERE project_id = ? AND path = ?")
            .bind(project_id)
            .bind(path)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
