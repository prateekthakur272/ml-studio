//! The datasets a project has mounted on this computer: a name and the path where the data is (see migration 0010).

use serde::Serialize;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::files::now;
use crate::project_files::{file_key, ProjectFiles, Sealed};

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct DatasetMount {
    pub name: String,
    pub path: String,
    #[ts(type = "number")]
    pub mounted_at: i64,
}

/// A mount name: what a workflow or a run says instead of a path.
pub fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 40
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

/// Mounts by name, of two kinds: datasets (`mounts.datasets` in `projectspec.json`) and folders of sample data (`mounts.dir`). The
/// same rules, the same sealing; only the list and the kind in the seal differ.
#[derive(Clone)]
pub struct DatasetMounts {
    files: ProjectFiles,
    directories: bool,
    kind: &'static str,
    what: &'static str,
}

impl DatasetMounts {
    pub fn new(files: ProjectFiles) -> Self {
        Self {
            files,
            directories: false,
            kind: "mount",
            what: "dataset",
        }
    }

    /// Folders of sample data.
    pub fn directories(files: ProjectFiles) -> Self {
        Self {
            files,
            directories: true,
            kind: "directory",
            what: "directory",
        }
    }

    /// Mounts `path` (a full path, resolved by the caller) as `name`. A name that is already mounted points to the
    /// new path afterwards (mounting again is how a dataset is moved).
    pub async fn mount(&self, project_id: &str, name: &str, path: &str) -> Result<()> {
        if !valid_name(name) {
            return Err(AppError::invalid(format!(
                "A {} name is 1 to 40 letters, digits, - or _.",
                self.what
            )));
        }
        if path.is_empty()
            || path.contains('\0')
            || !path.starts_with('/') && !path.chars().nth(1).is_some_and(|c| c == ':')
        {
            return Err(AppError::invalid(format!(
                "A {} is mounted by its full path.",
                self.what
            )));
        }
        let mac = self
            .files
            .seal()
            .mac(&[self.kind, &file_key(project_id), name, path]);
        let directories = self.directories;
        self.files
            .edit_approvals(project_id, |a| {
                let list = if directories {
                    &mut a.directories
                } else {
                    &mut a.datasets
                };
                list.retain(|m| m.key != name);
                list.push(Sealed {
                    key: name.to_string(),
                    value: path.to_string(),
                    at: now(),
                    mac,
                });
            })
            .await
    }

    /// By name.
    pub async fn list(&self, project_id: &str) -> Result<Vec<DatasetMount>> {
        let approvals = self.files.approvals(project_id).await?;
        let list = if self.directories {
            approvals.directories
        } else {
            approvals.datasets
        };
        let mut mounts: Vec<DatasetMount> = list
            .into_iter()
            .filter(|m| {
                self.files.seal().verify(
                    &[self.kind, &file_key(project_id), &m.key, &m.value],
                    &m.mac,
                )
            })
            .map(|m| DatasetMount {
                name: m.key,
                path: m.value,
                mounted_at: m.at,
            })
            .collect();
        mounts.sort_by_key(|m| m.name.to_lowercase());
        Ok(mounts)
    }

    pub async fn unmount(&self, project_id: &str, name: &str) -> Result<()> {
        let directories = self.directories;
        self.files
            .edit_approvals(project_id, |a| {
                let list = if directories {
                    &mut a.directories
                } else {
                    &mut a.datasets
                };
                list.retain(|m| m.key != name);
            })
            .await
    }
}
