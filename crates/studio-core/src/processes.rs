//! The process registry in files: what the supervisor reports is kept, one file per process, so a restart can find out
//! what happened to the processes of the last run. They are in the app's folder (`processes/<id>.json`): they are about
//! this computer, and a project's folder holds nothing of them.

use std::path::{Path, PathBuf};

use async_trait::async_trait;
use supervisor::{ProcessInfo, ProcessStore};

use crate::error::Result;
use crate::files;
use crate::project_files::ProjectFiles;

const UNFINISHED: [&str; 5] = ["Created", "Queued", "Starting", "Running", "Stopping"];

#[derive(Clone)]
pub struct ProcessRecords {
    files: ProjectFiles,
}

fn read_all(dir: &Path) -> Vec<ProcessInfo> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return vec![];
    };
    entries
        .flatten()
        .filter(|e| e.path().extension().is_some_and(|x| x == "json"))
        .filter_map(|e| match files::read_json::<ProcessInfo>(&e.path()) {
            Ok(info) => info,
            Err(error) => {
                tracing::warn!(%error, "a process record was skipped");
                None
            }
        })
        .collect()
}

impl ProcessRecords {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    fn folder(&self) -> PathBuf {
        self.files.app_dir().join("processes")
    }

    pub async fn save(&self, info: &ProcessInfo) -> Result<()> {
        if !files::safe_id(&info.id) {
            return Ok(());
        }
        let _guard = self.files.guard().await;
        files::write_json(&self.folder().join(format!("{}.json", info.id)), info)
    }

    /// Newest first.
    pub async fn history(&self, project_id: &str, limit: u32) -> Result<Vec<ProcessInfo>> {
        self.files.root_of(project_id).await?;
        let mut all: Vec<ProcessInfo> = read_all(&self.folder())
            .into_iter()
            .filter(|p| p.owner_project_id.as_deref() == Some(project_id))
            .collect();
        all.sort_by_key(|p| std::cmp::Reverse(p.created_at));
        all.truncate(limit.min(1000) as usize);
        Ok(all)
    }
}

#[async_trait]
impl ProcessStore for ProcessRecords {
    async fn upsert(&self, info: &ProcessInfo) {
        if let Err(error) = self.save(info).await {
            tracing::error!(%error, id = %info.id, "could not save a process record");
        }
    }

    async fn load_unfinished(&self) -> Vec<ProcessInfo> {
        read_all(&self.folder())
            .into_iter()
            .filter(|info| UNFINISHED.contains(&format!("{:?}", info.state).as_str()))
            .collect()
    }
}
