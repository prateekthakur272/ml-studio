//! Which notebooks may run code. A notebook is trusted by the person, once, and what was trusted is its
//! exact content: a file changed by anything else (a git pull, another editor) must be trusted again.

use sha2::{Digest, Sha256};

use crate::error::Result;
use crate::files::now;
use crate::project_files::{file_key, ProjectFiles, Sealed};

#[derive(Clone)]
pub struct NotebookTrust {
    files: ProjectFiles,
}

fn hash(content: &[u8]) -> String {
    Sha256::digest(content)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

impl NotebookTrust {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    /// The hash of the notebook as it was trusted, if this machine's seal is on that record.
    async fn sealed(&self, project_id: &str, path: &str) -> Result<Option<String>> {
        let approvals = self.files.approvals(project_id).await?;
        Ok(approvals
            .notebooks
            .into_iter()
            .find(|n| n.key == path)
            .and_then(|n| {
                self.files
                    .seal()
                    .verify(&["notebook", &file_key(project_id), path, &n.value], &n.mac)
                    .then_some(n.value)
            }))
    }

    /// Trusts the notebook with this content (replacing what was trusted before for this path).
    pub async fn trust(&self, project_id: &str, path: &str, content: &[u8]) -> Result<()> {
        let sha = hash(content);
        let mac = self
            .files
            .seal()
            .mac(&["notebook", &file_key(project_id), path, &sha]);
        self.files
            .edit_approvals(project_id, |a| {
                a.notebooks.retain(|n| n.key != path);
                a.notebooks.push(Sealed {
                    key: path.to_string(),
                    value: sha,
                    at: now(),
                    mac,
                });
            })
            .await
    }

    pub async fn is_trusted(&self, project_id: &str, path: &str, content: &[u8]) -> Result<bool> {
        Ok(self
            .sealed(project_id, path)
            .await?
            .is_some_and(|stored| stored == hash(content)))
    }

    /// Whether the notebook was trusted at all (with any content): a saved edit of a trusted notebook stays trusted.
    pub async fn was_trusted(&self, project_id: &str, path: &str) -> Result<bool> {
        Ok(self.sealed(project_id, path).await?.is_some())
    }

    pub async fn revoke(&self, project_id: &str, path: &str) -> Result<()> {
        self.files
            .edit_approvals(project_id, |a| a.notebooks.retain(|n| n.key != path))
            .await
    }
}
