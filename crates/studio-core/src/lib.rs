//! The application core: everything that does not need a window. It is a
//! library so it can be tested without the web view.
//!
//! Nothing here is a database. A project keeps its records as files in its own folder (see `docs/rewrite/storage.md`)
//! and nothing else is added to it: its identity is its path. The app keeps a few JSON and YAML files in its own folder.

pub mod access_grants;
pub mod dataset_mounts;
pub mod error;
pub mod files;
pub mod interpreters;
pub mod manifest_trust;
pub mod model_versions;
pub mod notebooks;
pub mod processes;
pub mod project_files;
pub mod projects;
pub mod runs;
pub mod settings;
pub mod workflow_runs;
pub mod workspace;

use std::path::Path;
use std::sync::Arc;

pub use access_grants::{AccessGrant, AccessGrants};
pub use dataset_mounts::{DatasetMount, DatasetMounts};
pub use error::{AppError, ErrorCode, Result};
pub use files::Problem;
pub use interpreters::{InterpreterChoice, Interpreters};
pub use manifest_trust::ManifestTrust;
pub use model_versions::{ModelVersion, ModelVersions, NewVersion};
pub use notebooks::NotebookTrust;
pub use processes::ProcessRecords;
pub use project_files::{project_id, ProjectFiles, Seal};
pub use projects::{Project, Projects};
pub use runs::{NewRun, Run, Runs};
pub use settings::{AppSettings, Settings, Theme};
pub use workflow_runs::{WorkflowRun, WorkflowRuns};
pub use workspace::Workspaces;

/// The app's own files (settings, which folders are projects, process records) and the stores over each project's files.
#[derive(Clone)]
pub struct Core {
    pub files: ProjectFiles,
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
    pub directories: DatasetMounts,
}

impl Core {
    /// Opens the app's folder `app_dir` (made if needed). The seal key for approvals is kept in it (`trust.json`); a
    /// project's own records are in the project's folder.
    pub async fn open(app_dir: &Path) -> Result<Self> {
        std::fs::create_dir_all(app_dir)?;
        let seal = Seal::load_or_create(&app_dir.join("trust.json"))?;
        Ok(Self::over(ProjectFiles::new(
            app_dir.to_path_buf(),
            seal,
            None,
        )))
    }

    /// A core over a private, temporary app folder (tests); the folder goes when the last clone is dropped.
    pub async fn in_memory() -> Result<Self> {
        let dir = std::env::temp_dir().join(format!("mlstudio-app-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir)?;
        let cleanup = Arc::new(files::Cleanup(dir.clone()));
        Ok(Self::over(ProjectFiles::new(
            dir,
            Seal::random(),
            Some(cleanup),
        )))
    }

    /// The files of a project that cannot be used, and why. Nothing is changed.
    pub async fn check_project(&self, project_id: &str) -> Result<Vec<Problem>> {
        let root = self.files.root_of(project_id).await?;
        let mut problems = self.files.check_approvals(project_id);
        problems.extend(
            runs::check(&self.files)
                .into_iter()
                .filter(|p| p.path.contains(&format!("/runs/{project_id}/"))),
        );
        problems.extend(
            workflow_runs::check(&self.files)
                .into_iter()
                .filter(|p| p.path.contains(&format!("/runs/{project_id}/"))),
        );
        problems.extend(model_versions::check(&root));
        Ok(problems)
    }

    fn over(files: ProjectFiles) -> Self {
        let workspaces = Workspaces::new(files.clone());
        Self {
            projects: Projects::new(files.clone(), workspaces.clone()),
            settings: Settings::new(files.clone()),
            workspaces,
            processes: ProcessRecords::new(files.clone()),
            interpreters: Interpreters::new(files.clone()),
            notebook_trust: NotebookTrust::new(files.clone()),
            runs: Runs::new(files.clone()),
            workflow_runs: WorkflowRuns::new(files.clone()),
            models: ModelVersions::new(files.clone()),
            manifest_trust: ManifestTrust::new(files.clone()),
            access: AccessGrants::new(files.clone()),
            directories: DatasetMounts::directories(files.clone()),
            datasets: DatasetMounts::new(files.clone()),
            files,
        }
    }
}

#[cfg(test)]
mod tests;
