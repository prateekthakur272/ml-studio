//! The process registry in SQLite: what the supervisor reports is kept, so a
//! restart can find out what happened to the processes of the last run.

use async_trait::async_trait;
use supervisor::{ProcessInfo, ProcessStore};

use crate::error::Result;
use crate::storage::Db;

#[derive(Clone)]
pub struct ProcessRecords {
    db: Db,
}

impl ProcessRecords {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn save(&self, info: &ProcessInfo) -> Result<()> {
        sqlx::query(
            "INSERT INTO processes (id, project_id, job_id, state, created_at, info_json) \
             VALUES (?, ?, ?, ?, ?, ?) \
             ON CONFLICT(id) DO UPDATE SET state = excluded.state, info_json = excluded.info_json",
        )
        .bind(&info.id)
        .bind(&info.owner_project_id)
        .bind(&info.owner_job_id)
        .bind(format!("{:?}", info.state))
        .bind(info.created_at)
        .bind(serde_json::to_string(info)?)
        .execute(&self.db.pool)
        .await?;
        Ok(())
    }

    /// Newest first.
    pub async fn history(&self, project_id: &str, limit: u32) -> Result<Vec<ProcessInfo>> {
        let rows: Vec<(String,)> = sqlx::query_as(
            "SELECT info_json FROM processes WHERE project_id = ? ORDER BY created_at DESC LIMIT ?",
        )
        .bind(project_id)
        .bind(limit.min(1000))
        .fetch_all(&self.db.pool)
        .await?;
        Ok(rows
            .into_iter()
            .filter_map(|(json,)| serde_json::from_str(&json).ok())
            .collect())
    }
}

#[async_trait]
impl ProcessStore for ProcessRecords {
    async fn upsert(&self, info: &ProcessInfo) {
        if let Err(error) = self.save(info).await {
            tracing::error!(%error, id = %info.id, "could not save a process record");
        }
    }

    async fn load_unfinished(&self) -> Vec<ProcessInfo> {
        let rows: std::result::Result<Vec<(String,)>, _> = sqlx::query_as(
            "SELECT info_json FROM processes WHERE state IN ('Created','Queued','Starting','Running','Stopping')",
        )
        .fetch_all(&self.db.pool)
        .await;
        match rows {
            Ok(rows) => rows
                .into_iter()
                .filter_map(|(json,)| serde_json::from_str::<ProcessInfo>(&json).ok())
                .collect(),
            Err(error) => {
                tracing::error!(%error, "could not read the process records");
                vec![]
            }
        }
    }
}
