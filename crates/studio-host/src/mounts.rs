//! Datasets are not part of a project: they stay where they are and are **mounted by path**, read-only, never copied.
//! A mount gives a dataset a name in this project (the name a workflow or a run uses). The project file can declare
//! the names (`datasets:` in `mlstudio.yaml`); each computer mounts them where it keeps the data, and what is mounted
//! here wins over the path the file gives (which is the author's, and may not exist here).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde::Serialize;
use serde_json::{json, Value};
use studio_core::{AppError, Core, ErrorCode};
use ts_rs::TS;

use crate::access::{canonical, too_broad};
use crate::App;

type Reply<T> = Result<T, AppError>;

/// Where a dataset's mount comes from.
#[derive(Debug, Clone, Copy, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum MountSource {
    /// Mounted on this computer (kept by the app).
    Mounted,
    /// Only named in the project file: it is where the file says, which may not be where the data is here.
    Declared,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct MountInfo {
    pub name: String,
    pub path: String,
    pub source: MountSource,
    /// Whether the data is there now.
    pub exists: bool,
    /// The path the project file gives for this name, when it differs from what is mounted here.
    pub declared_path: Option<String>,
}

/// The names the project's manifest declares, as full paths (the file is read without needing approval: a name is only a
/// name until it is used, and using it needs approval of anything outside the project).
fn declared(root: &Path) -> BTreeMap<String, PathBuf> {
    crate::manifest::load(root)
        .ok()
        .flatten()
        .map(|m| m.declared_datasets(root))
        .unwrap_or_default()
}

/// Every dataset this project can name, for the screen: mounted here, and declared only.
pub(crate) async fn list_mounts(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<Vec<MountInfo>> {
    let declared = declared(root);
    let mut out: Vec<MountInfo> = vec![];
    for m in core.datasets.list(project_id).await? {
        let declared_path = declared
            .get(&m.name)
            .map(|p| p.display().to_string())
            .filter(|p| *p != m.path);
        out.push(MountInfo {
            exists: Path::new(&m.path).exists(),
            name: m.name,
            path: m.path,
            source: MountSource::Mounted,
            declared_path,
        });
    }
    for (name, path) in &declared {
        if !out.iter().any(|m| &m.name == name) {
            out.push(MountInfo {
                name: name.clone(),
                path: path.display().to_string(),
                source: MountSource::Declared,
                exists: path.exists(),
                declared_path: None,
            });
        }
    }
    out.sort_by_key(|m| m.name.to_lowercase());
    Ok(out)
}

/// The datasets a service of this project may read and a run may name: what the (approved) project file declares,
/// overridden by what is mounted here. Refuses, like everything that uses the file, when it asks for something that is
/// not approved yet.
pub(crate) async fn effective(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<BTreeMap<String, PathBuf>> {
    let mut found: BTreeMap<String, PathBuf> = BTreeMap::new();
    if let Some(manifest) = crate::manifest::gate(core, project_id, root).await? {
        found.extend(manifest.declared_datasets(root));
    }
    for m in core.datasets.list(project_id).await? {
        found.insert(m.name, PathBuf::from(m.path));
    }
    Ok(found)
}

/// A name for a folder that is a valid mount name: letters, digits, `-` and `_`, not already taken.
pub(crate) fn suggest_name(path: &Path, taken: &[String]) -> String {
    let stem = path
        .file_stem()
        .or_else(|| path.file_name())
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let mut base: String = stem
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '-'
            }
        })
        .collect();
    base = base.trim_matches('-').chars().take(36).collect();
    if base.is_empty() {
        base = "dataset".into();
    }
    if !taken.contains(&base) {
        return base;
    }
    (2..)
        .map(|n| format!("{base}-{n}"))
        .find(|c| !taken.contains(c))
        .expect("a free name")
}

/// Mounts `path` as `name` (a name is chosen from the folder when none is given). A name already mounted is moved.
pub(crate) async fn mount_with(
    core: &Core,
    project_id: &str,
    path: &str,
    name: Option<&str>,
) -> Reply<MountInfo> {
    let given = Path::new(path);
    let found = canonical(given);
    if !given.is_absolute() || !found.exists() {
        return Err(AppError::invalid(
            "Only a file or folder that exists can be mounted, by its full path.",
        ));
    }
    if too_broad(&found) {
        return Err(AppError::invalid("That is too broad: it would let the project read the whole disk or your whole home folder. Mount the dataset's own folder."));
    }
    let project = core.projects.get(project_id).await?;
    let taken: Vec<String> = list_mounts(core, project_id, Path::new(&project.root_path))
        .await?
        .into_iter()
        .map(|m| m.name)
        .collect();
    let name = match name {
        Some(n) => n.to_string(),
        None => suggest_name(&found, &taken),
    };
    core.datasets
        .mount(project_id, &name, &found.display().to_string())
        .await?;
    list_mounts(core, project_id, Path::new(&project.root_path))
        .await?
        .into_iter()
        .find(|m| m.name == name)
        .ok_or_else(|| {
            AppError::new(
                ErrorCode::Internal,
                "The dataset was mounted but is not listed.",
            )
        })
}

/// Replaces a dataset name in a run's settings by where it is mounted. A path stays a path.
pub(crate) async fn resolve_names(
    core: &Core,
    project_id: &str,
    root: &Path,
    kind: &str,
    config: &Value,
) -> Reply<Value> {
    let names = effective(core, project_id, root).await?;
    Ok(projectfile::resolve_config(kind, config, root, &names))
}

/// Refuses, with `NeedsAccess` marked as a mount, when a dataset is outside the project and not mounted: the screen
/// answers with "Mount this dataset?" instead of a general permission.
pub(crate) async fn require_mounted(core: &Core, project_id: &str, paths: &[String]) -> Reply<()> {
    let project = core.projects.get(project_id).await?;
    let missing =
        crate::access::ungranted(core, project_id, Path::new(&project.root_path), paths).await?;
    if missing.is_empty() {
        return Ok(());
    }
    Err(AppError::new(
        ErrorCode::NeedsAccess,
        format!("{} {} not mounted in this project yet. Mount it to continue (datasets stay where they are; the project only reads them).", missing.join(", "), if missing.len() == 1 { "is" } else { "are" }),
    )
    .with_details(json!({ "paths": missing, "mount": true })))
}

pub async fn dataset_mounts(app: &App, project_id: String) -> Reply<Vec<MountInfo>> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    list_mounts(&state.core, &project_id, Path::new(&project.root_path)).await
}

/// Mounts a dataset by its path (read-only; nothing is copied). Services restart under the new permissions when next used.
pub async fn dataset_mount(
    app: &App,
    project_id: String,
    path: String,
    name: Option<String>,
) -> Reply<MountInfo> {
    let state = app.state();
    mount_with(&state.core, &project_id, &path, name.as_deref()).await
}

/// Takes a dataset out of the project and stops its services so none keeps the access.
pub async fn dataset_unmount(app: &App, project_id: String, name: String) -> Reply<()> {
    let state = app.state();
    state.core.datasets.unmount(&project_id, &name).await?;
    state.workers.stop_project(&project_id).await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    async fn setup() -> (Core, String, PathBuf, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        (core, project.id, PathBuf::from(project.root_path), dir)
    }

    #[test]
    fn a_folder_becomes_a_valid_free_name() {
        assert_eq!(
            suggest_name(Path::new("/data/My Faces (v2)"), &[]),
            "My-Faces--v2"
        );
        assert_eq!(
            suggest_name(Path::new("/data/faces"), &["faces".into()]),
            "faces-2"
        );
        assert_eq!(
            suggest_name(
                Path::new("/data/faces"),
                &["faces".into(), "faces-2".into()]
            ),
            "faces-3"
        );
        assert_eq!(
            suggest_name(Path::new("/data/annotations.json"), &[]),
            "annotations"
        );
        assert_eq!(suggest_name(Path::new("/---"), &[]), "dataset");
        assert!(studio_core::dataset_mounts::valid_name(&suggest_name(
            Path::new("/d/ünï cödé"),
            &[]
        )));
    }

    #[tokio::test]
    async fn mounting_makes_a_dataset_readable_and_nameable_and_never_copies_it() {
        let (core, pid, root, _dir) = setup().await;
        let data = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(data.path().join("faces/a")).unwrap();
        std::fs::write(data.path().join("faces/a/1.png"), "x").unwrap();
        let faces = data.path().join("faces").display().to_string();
        assert_eq!(
            crate::access::ungranted(&core, &pid, &root, std::slice::from_ref(&faces))
                .await
                .unwrap(),
            vec![faces.clone()],
            "not readable before"
        );
        let m = mount_with(&core, &pid, &faces, None).await.unwrap();
        assert_eq!(
            (m.name.as_str(), m.source, m.exists),
            ("faces", MountSource::Mounted, true)
        );
        assert!(
            crate::access::ungranted(
                &core,
                &pid,
                &root,
                &[faces.clone(), format!("{faces}/a/1.png")]
            )
            .await
            .unwrap()
            .is_empty(),
            "readable, and what is inside it"
        );
        assert!(
            !root.join("faces").exists(),
            "nothing was copied into the project"
        );
        let named = resolve_names(
            &core,
            &pid,
            &root,
            "train",
            &json!({"dataset": "faces", "epochs": 1}),
        )
        .await
        .unwrap();
        assert_eq!(named["dataset"], m.path);
        let writable = crate::access::policy_for(&core, &pid, &root, workers::Role::Tasks, None)
            .await
            .unwrap();
        assert!(writable.readable.contains(&canonical(Path::new(&faces))));
        assert!(
            !writable
                .writable
                .iter()
                .any(|w| w.starts_with(canonical(Path::new(&faces)))),
            "datasets are read-only"
        );
    }

    #[tokio::test]
    async fn the_project_file_names_datasets_and_what_is_mounted_here_wins() {
        let (core, pid, root, _dir) = setup().await;
        let mine = tempfile::tempdir().unwrap();
        std::fs::write(
            root.join("mlstudio.yaml"),
            "version: 1\nname: x\ndatasets:\n  faces: /authors/machine/faces\n  cars: data/cars\n",
        )
        .unwrap();
        // The file asks for a place outside the project: it is not usable until approved.
        let e = effective(&core, &pid, &root).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::Untrusted);
        assert!(
            e.message.contains("/authors/machine/faces"),
            "{}",
            e.message
        );
        let listed = list_mounts(&core, &pid, &root).await.unwrap();
        assert_eq!(
            listed
                .iter()
                .map(|m| (m.name.as_str(), m.source, m.exists))
                .collect::<Vec<_>>(),
            vec![
                ("cars", MountSource::Declared, false),
                ("faces", MountSource::Declared, false)
            ],
            "listing needs no approval"
        );
        let fp = crate::manifest::load(&root)
            .unwrap()
            .unwrap()
            .grants()
            .fingerprint();
        crate::manifest::approve(&core, &pid, &root, &fp)
            .await
            .unwrap();
        assert_eq!(
            effective(&core, &pid, &root).await.unwrap()["faces"],
            Path::new("/authors/machine/faces")
        );
        // This computer keeps it elsewhere: its mount wins, and the listing shows the file's own path beside it.
        let here = mine.path().join("faces");
        std::fs::create_dir_all(&here).unwrap();
        mount_with(&core, &pid, &here.display().to_string(), Some("faces"))
            .await
            .unwrap();
        let names = effective(&core, &pid, &root).await.unwrap();
        assert_eq!(names["faces"], canonical(&here));
        assert_eq!(names["cars"], root.join("data/cars"));
        let info = list_mounts(&core, &pid, &root)
            .await
            .unwrap()
            .into_iter()
            .find(|m| m.name == "faces")
            .unwrap();
        assert_eq!(
            (info.source, info.declared_path.as_deref()),
            (MountSource::Mounted, Some("/authors/machine/faces"))
        );
        let named = resolve_names(
            &core,
            &pid,
            &root,
            "evaluate",
            &json!({"dataset": "faces", "model": "models/m.onnx"}),
        )
        .await
        .unwrap();
        assert_eq!(named["dataset"], canonical(&here).display().to_string());
    }

    #[tokio::test]
    async fn only_things_that_exist_and_are_narrow_can_be_mounted_and_a_refusal_asks_to_mount() {
        let (core, pid, _root, _dir) = setup().await;
        let home = std::env::var("HOME").unwrap();
        for bad in ["relative/dir", "/no/such/dataset", "/", home.as_str()] {
            assert_eq!(
                mount_with(&core, &pid, bad, None).await.unwrap_err().code,
                ErrorCode::InvalidRequest,
                "{bad}"
            );
        }
        assert!(mount_with(&core, &pid, "/tmp", Some("bad name"))
            .await
            .is_err());
        let e = require_mounted(&core, &pid, &["/mnt/faces".to_string()])
            .await
            .unwrap_err();
        assert_eq!(e.code, ErrorCode::NeedsAccess);
        let details: Value = serde_json::from_str(e.details.as_deref().unwrap()).unwrap();
        assert_eq!(
            (details["paths"].clone(), details["mount"].clone()),
            (json!(["/mnt/faces"]), json!(true))
        );
        assert!(e.message.contains("not mounted"));
        assert!(require_mounted(&core, &pid, &[]).await.is_ok());
    }
}
