//! Projects: a folder on disk the user works in, registered in the app
//! database. Creating or opening one makes `<root>/.mlstudio/` (per-project
//! data lives there, as in the current app: D-041).

use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};
use sqlx::Row;
use ts_rs::TS;

use crate::error::{AppError, ErrorCode, Result};
use crate::storage::{now, Db};

pub const PROJECT_DIR: &str = ".mlstudio";
const MAX_NAME: usize = 120;

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[ts(export)]
#[serde(rename_all = "camelCase")]
pub struct Project {
    pub id: String,
    pub name: String,
    pub root_path: String,
    #[ts(type = "number")]
    pub created_at: i64,
    #[ts(type = "number | null")]
    pub last_opened_at: Option<i64>,
}

#[derive(Clone)]
pub struct Projects {
    db: Db,
}

fn row(r: &sqlx::sqlite::SqliteRow) -> Project {
    Project {
        id: r.get("id"),
        name: r.get("name"),
        root_path: r.get("root_path"),
        created_at: r.get("created_at"),
        last_opened_at: r.get("last_opened_at"),
    }
}

/// A name for people: not empty, one line, not too long.
pub fn validate_name(name: &str) -> Result<String> {
    let name = name.trim();
    if name.is_empty() {
        return Err(AppError::invalid("A project needs a name."));
    }
    if name.chars().count() > MAX_NAME || name.chars().any(|c| c.is_control()) {
        return Err(AppError::invalid(format!(
            "A project name is one line of at most {MAX_NAME} characters."
        )));
    }
    Ok(name.to_string())
}

/// An absolute path without `..` parts. (Symlinks are resolved by the caller
/// where the path exists.)
pub fn validate_root(path: &str) -> Result<PathBuf> {
    let path = Path::new(path);
    if !path.is_absolute() {
        return Err(AppError::invalid(
            "The project folder must be an absolute path.",
        ));
    }
    if path.components().any(|c| matches!(c, Component::ParentDir)) {
        return Err(AppError::invalid(
            "The project folder must not contain '..'.",
        ));
    }
    Ok(path.to_path_buf())
}

impl Projects {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    /// Most recently opened first; never opened ones by creation time.
    pub async fn list(&self) -> Result<Vec<Project>> {
        let rows = sqlx::query(
            "SELECT id, name, root_path, created_at, last_opened_at FROM projects \
             ORDER BY COALESCE(last_opened_at, created_at) DESC",
        )
        .fetch_all(&self.db.pool)
        .await?;
        Ok(rows.iter().map(row).collect())
    }

    pub async fn get(&self, id: &str) -> Result<Project> {
        sqlx::query(
            "SELECT id, name, root_path, created_at, last_opened_at FROM projects WHERE id = ?",
        )
        .bind(id)
        .fetch_optional(&self.db.pool)
        .await?
        .map(|r| row(&r))
        .ok_or_else(|| AppError::not_found("That project is not in the list."))
    }

    /// Makes a new project: creates the folder if needed (it may exist, but
    /// must not already be a project) and registers it.
    pub async fn create(&self, name: &str, root: &str) -> Result<Project> {
        let name = validate_name(name)?;
        let root = validate_root(root)?;
        if root.join(PROJECT_DIR).exists() {
            return Err(AppError::new(
                ErrorCode::AlreadyExists,
                "That folder is already an ML Studio project; open it instead.",
            ));
        }
        tokio::fs::create_dir_all(root.join(PROJECT_DIR)).await?;
        self.register(&name, &root).await
    }

    /// Registers an existing folder (one made by this app or elsewhere); a
    /// folder that is already listed is just opened again.
    pub async fn open(&self, root: &str) -> Result<Project> {
        let root = validate_root(root)?;
        let meta = tokio::fs::metadata(&root)
            .await
            .map_err(|_| AppError::not_found("That folder does not exist."))?;
        if !meta.is_dir() {
            return Err(AppError::invalid("A project is a folder, not a file."));
        }
        let canonical = tokio::fs::canonicalize(&root).await?;
        let text = canonical.to_string_lossy().to_string();
        if let Some(found) = sqlx::query(
            "SELECT id, name, root_path, created_at, last_opened_at FROM projects WHERE root_path = ?",
        )
        .bind(&text)
        .fetch_optional(&self.db.pool)
        .await?
        {
            let project = row(&found);
            return self.touch(&project.id).await;
        }
        tokio::fs::create_dir_all(canonical.join(PROJECT_DIR)).await?;
        let name = canonical
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_else(|| "Project".into());
        self.register(&validate_name(&name)?, &canonical).await
    }

    async fn register(&self, name: &str, root: &Path) -> Result<Project> {
        let canonical = tokio::fs::canonicalize(root).await?;
        let text = canonical.to_string_lossy().to_string();
        let id = uuid::Uuid::new_v4().to_string();
        let at = now();
        let inserted = sqlx::query(
            "INSERT INTO projects (id, name, root_path, created_at, last_opened_at) VALUES (?, ?, ?, ?, ?)",
        )
        .bind(&id)
        .bind(name)
        .bind(&text)
        .bind(at)
        .bind(at)
        .execute(&self.db.pool)
        .await;
        match inserted {
            Ok(_) => self.get(&id).await,
            Err(sqlx::Error::Database(e)) if e.is_unique_violation() => Err(AppError::new(
                ErrorCode::AlreadyExists,
                "That folder is already in the project list.",
            )),
            Err(e) => Err(e.into()),
        }
    }

    /// Marks a project as just opened (for the recent list).
    pub async fn touch(&self, id: &str) -> Result<Project> {
        let changed = sqlx::query("UPDATE projects SET last_opened_at = ? WHERE id = ?")
            .bind(now())
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        if changed.rows_affected() == 0 {
            return Err(AppError::not_found("That project is not in the list."));
        }
        self.get(id).await
    }

    pub async fn rename(&self, id: &str, name: &str) -> Result<Project> {
        let name = validate_name(name)?;
        let changed = sqlx::query("UPDATE projects SET name = ? WHERE id = ?")
            .bind(&name)
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        if changed.rows_affected() == 0 {
            return Err(AppError::not_found("That project is not in the list."));
        }
        self.get(id).await
    }

    /// Removes it from the list only. The folder and its files stay.
    pub async fn remove(&self, id: &str) -> Result<()> {
        sqlx::query("DELETE FROM projects WHERE id = ?")
            .bind(id)
            .execute(&self.db.pool)
            .await?;
        Ok(())
    }
}
