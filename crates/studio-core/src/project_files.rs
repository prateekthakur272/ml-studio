//! Where a project's records are: its folder. The folder is the project's identity: its id is made from its path, so there
//! is no file in a project that says who it is. The app keeps one list (`projects.json`) of the folders it knows (and the
//! name the person gave a project, if any), and what the person approved on this machine is in the app's folder
//! (`approvals/<project id>.json`), each entry sealed: it is about this computer, not about the project.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::Sha256;
use tokio::sync::{Mutex, MutexGuard};

use crate::error::{AppError, Result};
use crate::files::{self, Cleanup};

const PROJECTS_FILE: &str = "projects.json";

/// A keyed hash for approvals. The key stays on this machine, outside every project, so a project folder that was
/// copied here (with whatever it says it approved) does not carry its approvals with it.
#[derive(Clone)]
pub struct Seal {
    key: Arc<[u8; 32]>,
}

impl Seal {
    pub fn random() -> Self {
        let mut key = [0u8; 32];
        key[..16].copy_from_slice(uuid::Uuid::new_v4().as_bytes());
        key[16..].copy_from_slice(uuid::Uuid::new_v4().as_bytes());
        Self { key: Arc::new(key) }
    }

    /// The key kept in `path` (a JSON file `{"version": 1, "key": "<hex>"}`): made on first use, readable by this user only.
    pub fn load_or_create(path: &Path) -> Result<Self> {
        #[derive(Serialize, Deserialize)]
        struct KeyFile {
            version: u32,
            key: String,
        }
        if let Ok(Some(file)) = files::read_json::<KeyFile>(path) {
            if let Some(key) = hex::decode(&file.key)
                .ok()
                .and_then(|b| <[u8; 32]>::try_from(b.as_slice()).ok())
            {
                return Ok(Self { key: Arc::new(key) });
            }
        }
        let seal = Self::random();
        files::write_json(
            path,
            &KeyFile {
                version: 1,
                key: hex::encode(seal.key.as_slice()),
            },
        )?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
        }
        Ok(seal)
    }

    /// The seal of a record: `kind`, the project and the record's fields.
    pub fn mac(&self, parts: &[&str]) -> String {
        let mut mac =
            <Hmac<Sha256> as Mac>::new_from_slice(self.key.as_slice()).expect("any key length");
        for part in parts {
            mac.update(part.as_bytes());
            mac.update(&[0]);
        }
        hex::encode(mac.finalize().into_bytes())
    }

    pub fn verify(&self, parts: &[&str], mac: &str) -> bool {
        let Ok(given) = hex::decode(mac) else {
            return false;
        };
        let mut check =
            <Hmac<Sha256> as Mac>::new_from_slice(self.key.as_slice()).expect("any key length");
        for part in parts {
            check.update(part.as_bytes());
            check.update(&[0]);
        }
        check.verify_slice(&given).is_ok()
    }
}

/// What a project says about itself.
#[derive(Debug, Clone)]
pub struct Meta {
    pub id: String,
    pub name: String,
    pub created_at: i64,
}

/// A project's id is its folder's path: the path is already unique, so there is nothing to make up. The same folder is
/// always the same project, and a copy of it, being another folder, is another project (what was approved for one is not
/// approved for the other).
pub fn project_id(root: &Path) -> String {
    root.to_string_lossy().into_owned()
}

/// The name the app gives the files it keeps for a project (what was approved, the work folders of its runs): a hash of
/// its id, since a path cannot be a file name.
pub fn file_key(project_id: &str) -> String {
    use sha2::Digest;
    let digest = Sha256::digest(project_id.as_bytes());
    format!("p-{}", hex::encode(&digest[..8]))
}

/// One approval entry: the thing approved, when, and this machine's seal on it.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Sealed {
    /// The first field of the thing approved (a path, a name, a fingerprint).
    pub key: String,
    /// The rest of what the seal covers (a hash, a path, a kind), if anything.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub value: String,
    pub at: i64,
    pub mac: String,
}

/// `<app>/approvals/<project id>.json`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub(crate) struct Approvals {
    pub version: u32,
    pub interpreter: Option<Sealed>,
    pub manifest: Option<Sealed>,
    pub notebooks: Vec<Sealed>,
    pub grants: Vec<Sealed>,
    pub datasets: Vec<Sealed>,
    pub directories: Vec<Sealed>,
}

/// One project folder in the app's list.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct PathEntry {
    pub path: String,
    pub last_opened_at: i64,
    /// The name the person gave the project in this app; without one, the project's own name (`projectspec.json`) or
    /// its folder's name is used.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
}

#[derive(Default, Serialize, Deserialize)]
struct PathsFile {
    version: u32,
    projects: Vec<PathEntry>,
}

struct Inner {
    app_dir: PathBuf,
    seal: Seal,
    /// Held while a record is read, changed and written back, so two changes never cross. A store resolves the project's
    /// folder *before* taking it.
    guard: Mutex<()>,
    /// project id -> folder, for the projects the app lists.
    known: Mutex<HashMap<String, PathBuf>>,
    _cleanup: Option<Arc<Cleanup>>,
}

/// Finds and reads the files of any listed project by its id.
#[derive(Clone)]
pub struct ProjectFiles {
    inner: Arc<Inner>,
}

impl ProjectFiles {
    pub(crate) fn new(app_dir: PathBuf, seal: Seal, cleanup: Option<Arc<Cleanup>>) -> Self {
        Self {
            inner: Arc::new(Inner {
                app_dir,
                seal,
                guard: Mutex::default(),
                known: Mutex::default(),
                _cleanup: cleanup,
            }),
        }
    }

    pub fn seal(&self) -> &Seal {
        &self.inner.seal
    }

    pub fn app_dir(&self) -> &Path {
        &self.inner.app_dir
    }

    /// Taken by a store around a read-change-write of one record. Never held while calling another store.
    pub(crate) async fn guard(&self) -> MutexGuard<'_, ()> {
        self.inner.guard.lock().await
    }

    // The list of project folders (the app's own record).

    pub(crate) fn read_paths(&self) -> Vec<PathEntry> {
        match files::read_json::<PathsFile>(&self.inner.app_dir.join(PROJECTS_FILE)) {
            Ok(file) => file.map(|f| f.projects).unwrap_or_default(),
            Err(error) => {
                tracing::error!(%error, "the list of projects could not be read");
                vec![]
            }
        }
    }

    pub(crate) fn write_paths(&self, projects: Vec<PathEntry>) -> Result<()> {
        files::write_json(
            &self.inner.app_dir.join(PROJECTS_FILE),
            &PathsFile {
                version: 1,
                projects,
            },
        )
    }

    // A project's identity.

    /// The project in `root`: its id (from the path), its name and when the folder was made. The name is the one the
    /// person gave it here, else the one in `projectspec.json`, else `fallback`, else the folder's name.
    pub async fn open_root(&self, root: &Path, fallback: &str) -> Result<Meta> {
        let id = project_id(root);
        let given = self
            .read_paths()
            .into_iter()
            .find(|e| Path::new(&e.path) == root)
            .and_then(|e| e.name);
        let name = given
            .or_else(|| spec_name(root))
            .filter(|n| !n.trim().is_empty())
            .unwrap_or_else(|| {
                if fallback.trim().is_empty() {
                    folder_name(root)
                } else {
                    fallback.to_string()
                }
            });
        let created_at = std::fs::metadata(root)
            .ok()
            .and_then(|m| m.created().or_else(|_| m.modified()).ok())
            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        self.inner
            .known
            .lock()
            .await
            .insert(id.clone(), root.to_path_buf());
        Ok(Meta {
            id,
            name,
            created_at,
        })
    }

    /// The project's meta if its folder is there (it is noted); `None` when the folder is gone.
    pub async fn open_root_if_present(&self, root: &Path, name: &str) -> Option<Meta> {
        if !root.is_dir() {
            return None;
        }
        self.open_root(root, name).await.ok()
    }

    /// Reads which folders the app lists. A folder that is gone is skipped.
    pub async fn refresh(&self) -> Result<()> {
        for entry in self.read_paths() {
            let root = PathBuf::from(&entry.path);
            if root.is_dir() {
                self.open_root(&root, "").await?;
            }
        }
        Ok(())
    }

    /// The folder of a listed project.
    pub async fn root_of(&self, project_id: &str) -> Result<PathBuf> {
        if let Some(root) = self.inner.known.lock().await.get(project_id) {
            return Ok(root.clone());
        }
        self.refresh().await?;
        self.inner
            .known
            .lock()
            .await
            .get(project_id)
            .cloned()
            .ok_or_else(|| AppError::not_found("That project is not in the list."))
    }

    /// The project (id, folder) whose folder satisfies `has` (for the calls that name only a record).
    pub(crate) async fn find(&self, has: impl Fn(&Path) -> bool) -> Result<(String, PathBuf)> {
        for attempt in 0..2 {
            let all: Vec<(String, PathBuf)> = self
                .inner
                .known
                .lock()
                .await
                .iter()
                .map(|(id, root)| (id.clone(), root.clone()))
                .collect();
            if let Some(found) = all.into_iter().find(|(_, root)| has(root)) {
                return Ok(found);
            }
            if attempt == 0 {
                self.refresh().await?;
            }
        }
        Err(AppError::not_found("That record does not exist."))
    }

    /// Every listed project, as (id, folder).
    pub async fn all(&self) -> Result<Vec<(String, PathBuf)>> {
        self.refresh().await?;
        Ok(self
            .inner
            .known
            .lock()
            .await
            .iter()
            .map(|(id, root)| (id.clone(), root.clone()))
            .collect())
    }

    /// Forgets a project (it was taken off the list), and what the app approved and ran for it.
    pub async fn forget(&self, project_id: &str) {
        self.inner.known.lock().await.remove(project_id);
        let _ = std::fs::remove_file(self.approvals_path(project_id));
        // The work folders are the app's; the records are the project's and stay with it.
        let _ = std::fs::remove_dir_all(self.runs_dir(project_id));
    }

    // Runs. A run's record and metrics belong to the project (`<project>/runs/<run id>/`, small files that travel with
    // it); what the task makes while it runs (checkpoints, the raw output) is the app's, in `<app>/runs/<project id>/
    // <run id>/`, and can be large.

    /// A project's run records: `<project>/runs/`.
    pub fn records_dir(root: &Path) -> PathBuf {
        root.join("runs")
    }

    /// The app's work folders for a project's runs.
    pub fn runs_dir(&self, project_id: &str) -> PathBuf {
        self.inner.app_dir.join("runs").join(file_key(project_id))
    }

    /// The work folder of one run (a task is given it to write what it makes).
    pub fn run_folder(&self, project_id: &str, run_id: &str) -> PathBuf {
        self.runs_dir(project_id).join(run_id)
    }

    /// The project whose records hold `<run id>/<file>` under `runs/` (or `runs/workflows/` when `workflow`).
    pub(crate) async fn project_of_record(
        &self,
        run_id: &str,
        file: &str,
        workflow: bool,
    ) -> Option<(String, PathBuf)> {
        self.find(|root| {
            let base = Self::records_dir(root);
            let base = if workflow {
                base.join("workflows")
            } else {
                base
            };
            base.join(run_id).join(file).is_file()
        })
        .await
        .ok()
    }

    /// Copies the run history that earlier builds kept in the app's folder into the project's own `runs/`, for every
    /// record the project does not have yet. The app's copies are left where they are. Cheap and safe to repeat.
    pub(crate) fn adopt_history(&self, project_id: &str, root: &Path) {
        let legacy = self.runs_dir(project_id);
        let adopt = |from: &Path, to: &Path| {
            if to.join("run.json").exists() || !from.join("run.json").is_file() {
                return;
            }
            if std::fs::create_dir_all(to).is_err() {
                return;
            }
            for name in ["run.json", "metrics.jsonl"] {
                if from.join(name).is_file() {
                    let _ = std::fs::copy(from.join(name), to.join(name));
                }
            }
        };
        let base = Self::records_dir(root);
        for folder in files::subdirs(&legacy) {
            let Some(name) = folder.file_name().map(|n| n.to_string_lossy().to_string()) else {
                continue;
            };
            if name == "workflows" {
                for inner in files::subdirs(&folder) {
                    if let Some(id) = inner.file_name() {
                        adopt(&inner, &base.join("workflows").join(id));
                    }
                }
            } else {
                adopt(&folder, &base.join(&name));
            }
        }
    }

    /// Gives the project a name in this app (the project's own files are not changed).
    pub async fn set_name(&self, project_id: &str, name: &str) -> Result<()> {
        let root = self.root_of(project_id).await?;
        let text = root.to_string_lossy().to_string();
        let _guard = self.inner.guard.lock().await;
        let mut paths = self.read_paths();
        for entry in paths.iter_mut().filter(|e| e.path == text) {
            entry.name = Some(name.to_string());
        }
        self.write_paths(paths)
    }

    // Approvals.

    fn approvals_path(&self, project_id: &str) -> PathBuf {
        self.inner
            .app_dir
            .join("approvals")
            .join(format!("{}.json", file_key(project_id)))
    }

    /// What this project's file says was approved. A file that cannot be read approves nothing.
    pub(crate) async fn approvals(&self, project_id: &str) -> Result<Approvals> {
        self.root_of(project_id).await?;
        Ok(read_approvals(&self.approvals_path(project_id)))
    }

    /// Changes the approvals and writes them back.
    pub(crate) async fn edit_approvals<R>(
        &self,
        project_id: &str,
        change: impl FnOnce(&mut Approvals) -> R,
    ) -> Result<R> {
        self.root_of(project_id).await?;
        let _guard = self.inner.guard.lock().await;
        let path = self.approvals_path(project_id);
        let mut approvals = read_approvals(&path);
        let out = change(&mut approvals);
        approvals.version = 1;
        files::write_json(&path, &approvals)?;
        Ok(out)
    }

    /// The approvals file of a project, if it cannot be read.
    pub(crate) fn check_approvals(&self, project_id: &str) -> Vec<files::Problem> {
        let path = self.approvals_path(project_id);
        match files::read_json::<Approvals>(&path) {
            Err(error) => vec![files::Problem {
                path: path.to_string_lossy().to_string(),
                message: format!(
                    "{} Nothing is approved until it is fixed or removed.",
                    error.details.unwrap_or(error.message)
                ),
            }],
            Ok(_) => vec![],
        }
    }
}

fn read_approvals(path: &Path) -> Approvals {
    match files::read_json::<Approvals>(path) {
        Ok(found) => found.unwrap_or_default(),
        Err(error) => {
            tracing::warn!(%error, "the approvals file could not be read, so nothing is approved");
            Approvals::default()
        }
    }
}

/// The name in a project's `projectspec.json`, if it has one.
fn spec_name(root: &Path) -> Option<String> {
    let text = std::fs::read_to_string(root.join("projectspec.json")).ok()?;
    serde_json::from_str::<Value>(&text)
        .ok()?
        .get("name")?
        .as_str()
        .map(String::from)
}

pub fn folder_name(root: &Path) -> String {
    root.file_name()
        .map(|n| n.to_string_lossy().to_string())
        .filter(|n| !n.trim().is_empty())
        .unwrap_or_else(|| "Project".into())
}
