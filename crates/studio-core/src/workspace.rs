//! What the desktop app remembers about each project it has open, by the project's folder: the layout (panel sizes, open
//! tabs: the UI owns the shape, the backend stores it as an opaque, size-limited JSON document) and small pieces of UI
//! state such as breakpoints. It is the app's own state, so it is kept in the app's folder (`workspaces/<hash of the project's path>.json`), not in the project.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use sha2::{Digest, Sha256};

use crate::error::{AppError, Result};
use crate::files::{self, now};
use crate::project_files::ProjectFiles;

const MAX_BYTES: usize = 256 * 1024;

#[derive(Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Doc {
    version: u32,
    /// The project's folder this is about.
    root: String,
    layout: Option<Value>,
    state: Map<String, Value>,
    updated_at: i64,
}

/// The file the app keeps for a project's folder.
pub(crate) fn file_for(app_dir: &std::path::Path, root: &str) -> PathBuf {
    let hash = hex::encode(&Sha256::digest(root.as_bytes())[..10]);
    app_dir.join("workspaces").join(format!("{hash}.json"))
}

#[derive(Clone)]
pub struct Workspaces {
    files: ProjectFiles,
}

impl Workspaces {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    async fn root(&self, project_id: &str) -> Result<String> {
        Ok(self
            .files
            .root_of(project_id)
            .await?
            .to_string_lossy()
            .to_string())
    }

    fn read(&self, root: &str) -> Doc {
        files::read_json::<Doc>(&file_for(self.files.app_dir(), root))
            .ok()
            .flatten()
            .unwrap_or_default()
    }

    fn write(&self, root: &str, mut doc: Doc) -> Result<()> {
        doc.version = 1;
        doc.root = root.to_string();
        doc.updated_at = now();
        files::write_json(&file_for(self.files.app_dir(), root), &doc)
    }

    pub async fn load(&self, project_id: &str) -> Result<Option<String>> {
        let root = self.root(project_id).await?;
        Ok(self.read(&root).layout.map(|v| v.to_string()))
    }

    pub async fn save(&self, project_id: &str, layout_json: &str) -> Result<()> {
        if layout_json.len() > MAX_BYTES {
            return Err(AppError::invalid("The workspace state is too large."));
        }
        let layout: Value = serde_json::from_str(layout_json)
            .map_err(|_| AppError::invalid("The workspace state is not valid JSON."))?;
        let root = self.root(project_id).await?;
        let _guard = self.files.guard().await;
        let mut doc = self.read(&root);
        doc.layout = Some(layout);
        self.write(&root, doc)
    }

    /// A piece of UI state the app remembers for the project by name (`key` is a short name; the value is a JSON document).
    pub async fn get_state(&self, project_id: &str, key: &str) -> Result<Option<String>> {
        let root = self.root(project_id).await?;
        Ok(self.read(&root).state.get(key).map(|v| v.to_string()))
    }

    pub async fn set_state(&self, project_id: &str, key: &str, value_json: &str) -> Result<()> {
        if key.is_empty()
            || key.len() > 80
            || !key
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
        {
            return Err(AppError::invalid(
                "A state name is up to 80 letters, digits, . - or _.",
            ));
        }
        if value_json.len() > MAX_BYTES {
            return Err(AppError::invalid("That state is too large."));
        }
        let value: Value = serde_json::from_str(value_json)
            .map_err(|_| AppError::invalid("That state is not valid JSON."))?;
        let root = self.root(project_id).await?;
        let _guard = self.files.guard().await;
        let mut doc = self.read(&root);
        doc.state.insert(key.to_string(), value);
        self.write(&root, doc)
    }

    /// Forgets what the app kept for a project's folder (it was taken off the list).
    pub(crate) fn forget_root(&self, root: &str) {
        let _ = std::fs::remove_file(file_for(self.files.app_dir(), root));
    }
}
