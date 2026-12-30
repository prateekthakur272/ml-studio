//! What a project may read outside its own folder, as allowed by the person (in the app's folder, `approvals/<project id>.json`).

use serde::Serialize;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::files::now;
use crate::project_files::{file_key, ProjectFiles, Sealed};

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
    files: ProjectFiles,
}

impl AccessGrants {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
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
        let mac = self
            .files
            .seal()
            .mac(&["grant", &file_key(project_id), path]);
        self.files
            .edit_approvals(project_id, |a| {
                match a.grants.iter_mut().find(|g| g.key == path) {
                    Some(existing) => existing.mac = mac,
                    None => a.grants.push(Sealed {
                        key: path.to_string(),
                        value: String::new(),
                        at: now(),
                        mac,
                    }),
                }
            })
            .await
    }

    /// Oldest first.
    pub async fn list(&self, project_id: &str) -> Result<Vec<AccessGrant>> {
        let approvals = self.files.approvals(project_id).await?;
        let mut grants: Vec<AccessGrant> = approvals
            .grants
            .into_iter()
            // Only what this machine's seal is on: a record that came with the folder grants nothing.
            .filter(|g| {
                self.files
                    .seal()
                    .verify(&["grant", &file_key(project_id), &g.key], &g.mac)
            })
            .map(|g| AccessGrant {
                path: g.key,
                granted_at: g.at,
            })
            .collect();
        grants.sort_by(|a, b| a.granted_at.cmp(&b.granted_at).then(a.path.cmp(&b.path)));
        Ok(grants)
    }

    pub async fn remove(&self, project_id: &str, path: &str) -> Result<()> {
        self.files
            .edit_approvals(project_id, |a| a.grants.retain(|g| g.key != path))
            .await
    }
}
