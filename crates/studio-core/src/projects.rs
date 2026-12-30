//! Projects: a folder on disk the user works in. The app keeps only the folder's path (and when it was last opened, in
//! `projects.json`); the project's id, name and everything else about it is in the project's own folder.

use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, ErrorCode, Result};
use crate::files::now;
use crate::project_files::{folder_name, PathEntry, ProjectFiles};
use crate::workspace::Workspaces;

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

#[derive(Clone)]
pub struct Projects {
    files: ProjectFiles,
    workspaces: Workspaces,
}

impl Projects {
    pub fn new(files: ProjectFiles, workspaces: Workspaces) -> Self {
        Self { files, workspaces }
    }

    fn paths(&self) -> Vec<PathEntry> {
        let mut paths = self.files.read_paths();
        paths.sort_by_key(|p| std::cmp::Reverse(p.last_opened_at));
        paths
    }

    fn opened_at(&self, root_path: &str) -> Option<i64> {
        self.files
            .read_paths()
            .into_iter()
            .find(|p| p.path == root_path)
            .map(|p| p.last_opened_at)
    }

    async fn project_at(&self, root_path: &str, last_opened_at: i64) -> Project {
        let root = PathBuf::from(root_path);
        let name = folder_name(&root);
        match self.files.open_root_if_present(&root, &name).await {
            Some(meta) => Project {
                id: meta.id,
                name: meta.name,
                root_path: root_path.to_string(),
                created_at: meta.created_at,
                last_opened_at: Some(last_opened_at),
            },
            // The folder is gone (moved, on a drive that is not there): it stays in the list, and can be removed.
            None => Project {
                id: format!("missing-{}", missing_id(root_path)),
                name,
                root_path: root_path.to_string(),
                created_at: 0,
                last_opened_at: Some(last_opened_at),
            },
        }
    }

    /// Most recently opened first.
    pub async fn list(&self) -> Result<Vec<Project>> {
        let mut out = vec![];
        for entry in self.paths() {
            out.push(self.project_at(&entry.path, entry.last_opened_at).await);
        }
        Ok(out)
    }

    pub async fn get(&self, id: &str) -> Result<Project> {
        let root = self.files.root_of(id).await?;
        let text = root.to_string_lossy().to_string();
        let at = self
            .opened_at(&text)
            .ok_or_else(|| AppError::not_found("That project is not in the list."))?;
        Ok(self.project_at(&text, at).await)
    }

    /// Makes a new project: creates the folder if needed (it may exist, but must not already be a project) and lists it.
    pub async fn create(&self, name: &str, root: &str) -> Result<Project> {
        let name = validate_name(name)?;
        let root = validate_root(root)?;
        tokio::fs::create_dir_all(&root).await?;
        let canonical = tokio::fs::canonicalize(&root).await?;
        self.register(&canonical, Some(name)).await
    }

    /// Lists an existing folder (one made by this app or elsewhere); a folder that is already listed is just opened again.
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
        if self.opened_at(&text).is_some() {
            return self.touch_path(&text).await;
        }
        self.register(&canonical, None).await
    }

    async fn register(&self, root: &Path, name: Option<String>) -> Result<Project> {
        let text = root.to_string_lossy().to_string();
        {
            let _guard = self.files.guard().await;
            let mut paths = self.files.read_paths();
            if paths.iter().any(|p| p.path == text) {
                return Err(AppError::new(
                    ErrorCode::AlreadyExists,
                    "That folder is already in the project list.",
                ));
            }
            paths.push(PathEntry {
                path: text.clone(),
                last_opened_at: now(),
                name,
            });
            self.files.write_paths(paths)?;
        }
        self.touch_path(&text).await
    }

    async fn touch_path(&self, root_path: &str) -> Result<Project> {
        let at = now();
        {
            let _guard = self.files.guard().await;
            let mut paths = self.files.read_paths();
            for entry in paths.iter_mut().filter(|p| p.path == root_path) {
                entry.last_opened_at = at;
            }
            self.files.write_paths(paths)?;
        }
        Ok(self.project_at(root_path, at).await)
    }

    /// Marks a project as just opened (for the recent list).
    pub async fn touch(&self, id: &str) -> Result<Project> {
        let root = self.files.root_of(id).await?;
        let text = root.to_string_lossy().to_string();
        if self.opened_at(&text).is_none() {
            return Err(AppError::not_found("That project is not in the list."));
        }
        self.touch_path(&text).await
    }

    /// The name is the project's own (kept in its folder); the folder is not renamed.
    pub async fn rename(&self, id: &str, name: &str) -> Result<Project> {
        let name = validate_name(name)?;
        self.files.set_name(id, &name).await?;
        self.get(id).await
    }

    /// Takes it off the list only. The folder and everything in it stay, including its records.
    pub async fn remove(&self, id: &str) -> Result<()> {
        let mut gone: Vec<String> = vec![];
        if let Ok(root) = self.files.root_of(id).await {
            gone.push(root.to_string_lossy().to_string());
        } else if let Some(hash) = id.strip_prefix("missing-") {
            gone.extend(
                self.paths()
                    .into_iter()
                    .filter(|p| missing_id(&p.path) == hash)
                    .map(|p| p.path),
            );
        }
        {
            let _guard = self.files.guard().await;
            let mut paths = self.files.read_paths();
            paths.retain(|p| !gone.contains(&p.path));
            self.files.write_paths(paths)?;
        }
        // The layout and UI state the app kept for it go too: they were the app's.
        for path in &gone {
            self.workspaces.forget_root(path);
        }
        self.files.forget(id).await;
        Ok(())
    }
}

fn missing_id(path: &str) -> String {
    use sha2::{Digest, Sha256};
    hex::encode(&Sha256::digest(path.as_bytes())[..8])
}
