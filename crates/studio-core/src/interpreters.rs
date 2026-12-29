//! Which Python interpreter each project uses. Only the choice is stored (path and kind): what the
//! interpreter is gets asked of it each time, because it may have changed or gone.

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::{now, Db};

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct InterpreterChoice {
    pub path: String,
    pub kind: String,
}

#[derive(Clone)]
pub struct Interpreters {
    db: Db,
}

impl Interpreters {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn get(&self, project_id: &str) -> Result<Option<InterpreterChoice>> {
        let row: Option<(String, String)> =
            sqlx::query_as("SELECT path, kind FROM project_interpreters WHERE project_id = ?")
                .bind(project_id)
                .fetch_optional(&self.db.pool)
                .await?;
        Ok(row.map(|(path, kind)| InterpreterChoice { path, kind }))
    }

    pub async fn set(&self, project_id: &str, choice: &InterpreterChoice) -> Result<()> {
        if choice.path.is_empty() || choice.path.contains('\0') {
            return Err(AppError::invalid("An interpreter is given by its path."));
        }
        let saved = sqlx::query(
            "INSERT INTO project_interpreters (project_id, path, kind, selected_at) VALUES (?, ?, ?, ?) \
             ON CONFLICT(project_id) DO UPDATE SET path = excluded.path, kind = excluded.kind, selected_at = excluded.selected_at",
        )
        .bind(project_id)
        .bind(&choice.path)
        .bind(&choice.kind)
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

    pub async fn clear(&self, project_id: &str) -> Result<()> {
        sqlx::query("DELETE FROM project_interpreters WHERE project_id = ?")
            .bind(project_id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
