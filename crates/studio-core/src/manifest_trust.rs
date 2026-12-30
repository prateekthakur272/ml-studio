//! Which requests of a project's manifest the person has approved (in the app's folder, `approvals/<project id>.json`). Only the fingerprint is
//! kept, so approving one set of requests never approves a different one.

use crate::error::Result;
use crate::files::now;
use crate::project_files::{file_key, ProjectFiles, Sealed};

#[derive(Clone)]
pub struct ManifestTrust {
    files: ProjectFiles,
}

impl ManifestTrust {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    /// Approves exactly this fingerprint for the project (replacing an earlier approval).
    pub async fn trust(&self, project_id: &str, fingerprint: &str) -> Result<()> {
        let mac = self
            .files
            .seal()
            .mac(&["manifest", &file_key(project_id), fingerprint]);
        self.files
            .edit_approvals(project_id, |a| {
                a.manifest = Some(Sealed {
                    key: fingerprint.to_string(),
                    value: String::new(),
                    at: now(),
                    mac,
                })
            })
            .await
    }

    pub async fn is_trusted(&self, project_id: &str, fingerprint: &str) -> Result<bool> {
        let approvals = self.files.approvals(project_id).await?;
        // A record without this machine's seal is not an approval.
        Ok(approvals.manifest.is_some_and(|m| {
            m.key == fingerprint
                && self
                    .files
                    .seal()
                    .verify(&["manifest", &file_key(project_id), &m.key], &m.mac)
        }))
    }

    pub async fn revoke(&self, project_id: &str) -> Result<()> {
        self.files
            .edit_approvals(project_id, |a| a.manifest = None)
            .await
    }
}
