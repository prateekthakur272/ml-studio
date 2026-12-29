//! The application core: everything that does not need a window. It is a
//! library so it can be tested without the web view.

pub mod access_grants;
pub mod dataset_mounts;
pub mod error;
pub mod interpreters;
pub mod manifest_trust;
pub mod model_versions;
pub mod notebooks;
pub mod processes;
pub mod projects;
pub mod runs;
pub mod settings;
pub mod storage;
pub mod workflow_runs;
pub mod workspace;

use std::path::Path;

pub use access_grants::{AccessGrant, AccessGrants};
pub use dataset_mounts::{DatasetMount, DatasetMounts};
pub use error::{AppError, ErrorCode, Result};
pub use interpreters::{InterpreterChoice, Interpreters};
pub use manifest_trust::ManifestTrust;
pub use model_versions::{ModelVersion, ModelVersions, NewVersion};
pub use notebooks::NotebookTrust;
pub use processes::ProcessRecords;
pub use projects::{Project, Projects};
pub use runs::{NewRun, Run, Runs};
pub use settings::{AppSettings, Settings, Theme};
pub use storage::Db;
pub use workflow_runs::{WorkflowRun, WorkflowRuns};
pub use workspace::Workspaces;

/// All the stores over one database.
#[derive(Clone)]
pub struct Core {
    pub projects: Projects,
    pub settings: Settings,
    pub workspaces: Workspaces,
    pub processes: ProcessRecords,
    pub interpreters: Interpreters,
    pub notebook_trust: NotebookTrust,
    pub runs: Runs,
    pub workflow_runs: WorkflowRuns,
    pub models: ModelVersions,
    pub manifest_trust: ManifestTrust,
    pub access: AccessGrants,
    pub datasets: DatasetMounts,
}

impl Core {
    pub async fn open(database: &Path) -> Result<Self> {
        Ok(Self::over(Db::open(database).await?))
    }

    pub async fn in_memory() -> Result<Self> {
        Ok(Self::over(Db::in_memory().await?))
    }

    fn over(db: Db) -> Self {
        Self {
            projects: Projects::new(db.clone()),
            settings: Settings::new(db.clone()),
            workspaces: Workspaces::new(db.clone()),
            processes: ProcessRecords::new(db.clone()),
            interpreters: Interpreters::new(db.clone()),
            notebook_trust: NotebookTrust::new(db.clone()),
            runs: Runs::new(db.clone()),
            workflow_runs: WorkflowRuns::new(db.clone()),
            models: ModelVersions::new(db.clone()),
            manifest_trust: ManifestTrust::new(db.clone()),
            access: AccessGrants::new(db.clone()),
            datasets: DatasetMounts::new(db),
        }
    }
}

#[cfg(test)]
mod tests;
