//! Which requests of a project's manifest the person has approved (see migration 0008). Only the fingerprint is
//! kept, so approving one set of requests never approves a different one.

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

#[derive(Clone)]
pub struct ManifestTrust {
    db: Db,
}

impl ManifestTrust {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Approves exactly this fingerprint for the project (replacing an earlier approval).
    pub async fn trust(&self, project_id: &str, fingerprint: &str) -> Result<()> {
        let saved = sqlx::query(
            "INSERT INTO manifest_trust (project_id, fingerprint, trusted_at) VALUES (?, ?, ?) \
             ON CONFLICT(project_id) DO UPDATE SET fingerprint = excluded.fingerprint, trusted_at = excluded.trusted_at",
        )
        .bind(project_id)
        .bind(fingerprint)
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

    pub async fn is_trusted(&self, project_id: &str, fingerprint: &str) -> Result<bool> {
        let found: Option<(String,)> =
            sqlx::query_as("SELECT fingerprint FROM manifest_trust WHERE project_id = ?")
                .bind(project_id)
                .fetch_optional(&self.db.pool)
                .await?;
        Ok(found.is_some_and(|(stored,)| stored == fingerprint))
    }

    pub async fn revoke(&self, project_id: &str) -> Result<()> {
        sqlx::query("DELETE FROM manifest_trust WHERE project_id = ?")
            .bind(project_id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
