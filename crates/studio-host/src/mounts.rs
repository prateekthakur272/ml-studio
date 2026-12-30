//! Datasets are not part of a project: they stay where they are and are **mounted by path**, read-only, never copied.
//! A mount gives a dataset a name in this project (the name a workflow or a run uses). The project file can declare
//! the names (`datasets:` in `projectspec.json`); each computer mounts them where it keeps the data, and what is mounted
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

/// The two kinds of mount: datasets (`mounts: datasets:`) and folders of sample data (`mounts: dir:`), both in `projectspec.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Kind {
    Datasets,
    Directories,
}

impl Kind {
    fn store(self, core: &Core) -> &studio_core::DatasetMounts {
        match self {
            Kind::Datasets => &core.datasets,
            Kind::Directories => &core.directories,
        }
    }

    fn entries(self, mounts: &projectfile::mounts::Mounts) -> &BTreeMap<String, String> {
        match self {
            Kind::Datasets => &mounts.datasets,
            Kind::Directories => &mounts.directories,
        }
    }

    fn entries_mut(
        self,
        mounts: &mut projectfile::mounts::Mounts,
    ) -> &mut BTreeMap<String, String> {
        match self {
            Kind::Datasets => &mut mounts.datasets,
            Kind::Directories => &mut mounts.directories,
        }
    }

    fn write(self, root: &Path, mounts: &projectfile::mounts::Mounts) -> std::io::Result<()> {
        match self {
            Kind::Datasets => projectfile::mounts::write_datasets(root, &mounts.datasets),
            Kind::Directories => projectfile::mounts::write_directories(root, &mounts.directories),
        }
    }

    fn word(self) -> &'static str {
        match self {
            Kind::Datasets => "dataset",
            Kind::Directories => "folder",
        }
    }

    fn base_name(self) -> &'static str {
        match self {
            Kind::Datasets => "dataset",
            Kind::Directories => "samples",
        }
    }
}

/// The names the project's mounts files declare, as full paths (the files are read without needing approval: a name is
/// only a name until it is used, and using it needs approval of anything outside the project).
fn declared(root: &Path, kind: Kind) -> BTreeMap<String, PathBuf> {
    projectfile::mounts::load(root)
        .map(|m| match kind {
            Kind::Datasets => m.dataset_paths(root),
            Kind::Directories => m.directory_paths(root),
        })
        .unwrap_or_default()
}

/// Every mount of a kind this project can name, for the screen: mounted here, and declared only.
#[cfg(test)]
pub(crate) async fn list_mounts(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<Vec<MountInfo>> {
    list_kind(core, project_id, root, Kind::Datasets).await
}

async fn list_kind(
    core: &Core,
    project_id: &str,
    root: &Path,
    kind: Kind,
) -> Reply<Vec<MountInfo>> {
    let declared = declared(root, kind);
    let mut out: Vec<MountInfo> = vec![];
    for m in kind.store(core).list(project_id).await? {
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
    // A path is mounted once: whatever other names the files give it are the same data (a folder is its path).
    out = one_per_path(out);
    out.sort_by_key(|m| m.name.to_lowercase());
    Ok(out)
}

/// Keeps one entry for each canonical path: one mounted here before one only declared, then the shortest name.
fn one_per_path(all: Vec<MountInfo>) -> Vec<MountInfo> {
    let mut all = all;
    all.sort_by(|a, b| {
        (a.source == MountSource::Declared)
            .cmp(&(b.source == MountSource::Declared))
            .then(a.name.len().cmp(&b.name.len()))
            .then(a.name.cmp(&b.name))
    });
    let mut seen = std::collections::HashSet::new();
    all.into_iter()
        .filter(|m| seen.insert(canonical(Path::new(&m.path))))
        .collect()
}

/// Takes out the extra names that earlier builds gave a path that was already mounted (`train`, `train-2`, `train-3` for
/// one folder), keeping the shortest. Only what this computer mounted and the file declares under those names goes.
async fn prune_duplicates(core: &Core, project_id: &str, root: &Path, kind: Kind) -> Reply<()> {
    let mut mounted = kind.store(core).list(project_id).await?;
    mounted.sort_by(|a, b| a.name.len().cmp(&b.name.len()).then(a.name.cmp(&b.name)));
    let mut seen = std::collections::HashSet::new();
    for m in mounted {
        if seen.insert(canonical(Path::new(&m.path))) {
            continue;
        }
        kind.store(core).unmount(project_id, &m.name).await?;
        undeclare(core, project_id, root, kind, &m.name, &m.path).await?;
    }
    Ok(())
}

/// The datasets a service of this project may read and a run may name: what the (approved) mounts file declares,
/// overridden by what is mounted here. Refuses, like everything that uses the project's files, when they ask for
/// something that is not approved yet.
pub(crate) async fn effective(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<BTreeMap<String, PathBuf>> {
    effective_kind(core, project_id, root, Kind::Datasets).await
}

/// The same for the folders of sample data (what notebooks reach by name, and may read).
pub(crate) async fn effective_directories(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<BTreeMap<String, PathBuf>> {
    effective_kind(core, project_id, root, Kind::Directories).await
}

async fn effective_kind(
    core: &Core,
    project_id: &str,
    root: &Path,
    kind: Kind,
) -> Reply<BTreeMap<String, PathBuf>> {
    crate::manifest::gate(core, project_id, root).await?;
    let mut found = declared(root, kind);
    for m in kind.store(core).list(project_id).await? {
        found.insert(m.name, PathBuf::from(m.path));
    }
    Ok(found)
}

/// Writes a mount the person made into the project's file (`mounts:` in `projectspec.json`), unless the file already names it (the
/// file's own entry stays, and what is mounted here overrides it). What the person approved before stays approved: the
/// new fingerprint is trusted when the old one was.
async fn declare(
    core: &Core,
    project_id: &str,
    root: &Path,
    kind: Kind,
    name: &str,
    path: &str,
) -> Reply<()> {
    let mut mounts = projectfile::mounts::load(root)
        .map_err(|e| AppError::new(ErrorCode::InvalidRequest, e.to_string()))?;
    if kind.entries(&mounts).contains_key(name) {
        return Ok(());
    }
    let was_approved = !matches!(
        crate::manifest::gate(core, project_id, root).await,
        Err(ref e) if e.code == ErrorCode::Untrusted
    );
    kind.entries_mut(&mut mounts)
        .insert(name.to_string(), path.to_string());
    kind.write(root, &mounts).map_err(|e| {
        AppError::new(ErrorCode::Io, "The mounts file could not be written.").with_details(e)
    })?;
    if was_approved {
        crate::manifest::keep_approved(core, project_id, root).await?;
    }
    Ok(())
}

/// Takes a mount out of the project's file when the file holds exactly what was mounted.
async fn undeclare(
    core: &Core,
    project_id: &str,
    root: &Path,
    kind: Kind,
    name: &str,
    path: &str,
) -> Reply<()> {
    let Ok(mut mounts) = projectfile::mounts::load(root) else {
        return Ok(());
    };
    if kind.entries(&mounts).get(name).map(String::as_str) != Some(path) {
        return Ok(());
    }
    let was_approved = !matches!(
        crate::manifest::gate(core, project_id, root).await,
        Err(ref e) if e.code == ErrorCode::Untrusted
    );
    kind.entries_mut(&mut mounts).remove(name);
    kind.write(root, &mounts).map_err(|e| {
        AppError::new(ErrorCode::Io, "The mounts file could not be written.").with_details(e)
    })?;
    if was_approved {
        crate::manifest::keep_approved(core, project_id, root).await?;
    }
    Ok(())
}

/// A name for a folder that is a valid mount name: letters, digits, `-` and `_`, not already taken.
pub(crate) fn suggest_name(path: &Path, taken: &[String], fallback: &str) -> String {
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
        base = fallback.into();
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
#[cfg(test)]
pub(crate) async fn mount_with(
    core: &Core,
    project_id: &str,
    path: &str,
    name: Option<&str>,
) -> Reply<MountInfo> {
    mount_kind(core, project_id, path, name, Kind::Datasets).await
}

async fn mount_kind(
    core: &Core,
    project_id: &str,
    path: &str,
    name: Option<&str>,
    kind: Kind,
) -> Reply<MountInfo> {
    let given = Path::new(path);
    let found = canonical(given);
    if !given.is_absolute() || !found.exists() {
        return Err(AppError::invalid(
            "Only a file or folder that exists can be mounted, by its full path.",
        ));
    }
    if too_broad(&found) {
        return Err(AppError::invalid(format!("That is too broad: it would let the project read the whole disk or your whole home folder. Mount the {}'s own folder.", kind.word())));
    }
    let project = core.projects.get(project_id).await?;
    let root = Path::new(&project.root_path);
    prune_duplicates(core, project_id, root, kind).await?;
    let listed = list_kind(core, project_id, root, kind).await?;
    // The path is what identifies a mount: mounting what is already mounted gives back that mount, under the name it
    // has (or the one asked for, which renames it).
    if let Some(same) = listed
        .iter()
        .find(|m| canonical(Path::new(&m.path)) == found)
    {
        match name {
            None => return Ok(same.clone()),
            Some(n) if n == same.name => return Ok(same.clone()),
            Some(_) => {
                kind.store(core).unmount(project_id, &same.name).await?;
                undeclare(core, project_id, root, kind, &same.name, &same.path).await?;
            }
        }
    }
    let taken: Vec<String> = listed.into_iter().map(|m| m.name).collect();
    let name = match name {
        Some(n) => n.to_string(),
        None => suggest_name(&found, &taken, kind.base_name()),
    };
    let text = found.display().to_string();
    kind.store(core).mount(project_id, &name, &text).await?;
    declare(core, project_id, root, kind, &name, &text).await?;
    list_kind(core, project_id, root, kind)
        .await?
        .into_iter()
        .find(|m| m.name == name)
        .ok_or_else(|| {
            AppError::new(
                ErrorCode::Internal,
                format!("The {} was mounted but is not listed.", kind.word()),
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
    prune_duplicates(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        Kind::Datasets,
    )
    .await?;
    list_kind(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        Kind::Datasets,
    )
    .await
}

/// Mounts a dataset by its path (read-only; nothing is copied) and writes it under `mounts: datasets:` in `projectspec.json`. Services restart
/// under the new permissions when next used.
pub async fn dataset_mount(
    app: &App,
    project_id: String,
    path: String,
    name: Option<String>,
) -> Reply<MountInfo> {
    let state = app.state();
    mount_kind(
        &state.core,
        &project_id,
        &path,
        name.as_deref(),
        Kind::Datasets,
    )
    .await
}

/// Takes a dataset out of the project and stops its services so none keeps the access.
pub async fn dataset_unmount(app: &App, project_id: String, name: String) -> Reply<()> {
    unmount_kind(app, &project_id, &name, Kind::Datasets).await
}

/// The folders of sample data (`mounts: dir:`), for testing; notebooks reach them by name.
pub async fn directory_mounts(app: &App, project_id: String) -> Reply<Vec<MountInfo>> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    prune_duplicates(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        Kind::Directories,
    )
    .await?;
    list_kind(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        Kind::Directories,
    )
    .await
}

pub async fn directory_mount(
    app: &App,
    project_id: String,
    path: String,
    name: Option<String>,
) -> Reply<MountInfo> {
    let state = app.state();
    mount_kind(
        &state.core,
        &project_id,
        &path,
        name.as_deref(),
        Kind::Directories,
    )
    .await
}

pub async fn directory_unmount(app: &App, project_id: String, name: String) -> Reply<()> {
    unmount_kind(app, &project_id, &name, Kind::Directories).await
}

async fn unmount_kind(app: &App, project_id: &str, name: &str, kind: Kind) -> Reply<()> {
    let state = app.state();
    let project = state.core.projects.get(project_id).await?;
    let mounted = kind
        .store(&state.core)
        .list(project_id)
        .await?
        .into_iter()
        .find(|m| m.name == name);
    kind.store(&state.core).unmount(project_id, name).await?;
    if let Some(m) = mounted {
        undeclare(
            &state.core,
            project_id,
            Path::new(&project.root_path),
            kind,
            name,
            &m.path,
        )
        .await?;
    }
    state.workers.stop_project(project_id).await;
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
            suggest_name(Path::new("/data/My Faces (v2)"), &[], "dataset"),
            "My-Faces--v2"
        );
        assert_eq!(
            suggest_name(Path::new("/data/faces"), &["faces".into()], "dataset"),
            "faces-2"
        );
        assert_eq!(
            suggest_name(
                Path::new("/data/faces"),
                &["faces".into(), "faces-2".into()],
                "dataset"
            ),
            "faces-3"
        );
        assert_eq!(
            suggest_name(Path::new("/data/annotations.json"), &[], "dataset"),
            "annotations"
        );
        assert_eq!(suggest_name(Path::new("/---"), &[], "dataset"), "dataset");
        assert!(studio_core::dataset_mounts::valid_name(&suggest_name(
            Path::new("/d/ünï cödé"),
            &[],
            "dataset"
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
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"p\", \"mounts\": {\"datasets\": [{\"name\": \"faces\", \"path\": \"/authors/machine/faces\"}, {\"name\": \"cars\", \"path\": \"data/cars\"}]}}",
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
        let fp = crate::manifest::grants_at(&root).unwrap().1.fingerprint();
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

    #[tokio::test]
    async fn mounting_writes_the_projects_mounts_file_and_what_was_approved_stays_approved() {
        let (core, pid, root, _dir) = setup().await;
        let data = tempfile::tempdir().unwrap();
        let coco = data.path().join("coco");
        std::fs::create_dir_all(&coco).unwrap();
        let text = canonical(&coco).display().to_string();
        let made = mount_kind(
            &core,
            &pid,
            &coco.display().to_string(),
            Some("coco"),
            Kind::Datasets,
        )
        .await
        .unwrap();
        assert_eq!(made.name, "coco");
        // It is in the project's file, where it can be read, shared and edited, and the person's own mount needs no second approval.
        let file = projectfile::mounts::load(&root).unwrap();
        assert_eq!(file.datasets["coco"], text);
        assert_eq!(
            effective(&core, &pid, &root).await.unwrap()["coco"],
            Path::new(&text)
        );
        // A name the file already has keeps the file's path; what is mounted here overrides it on this computer.
        let other = data.path().join("coco2");
        std::fs::create_dir_all(&other).unwrap();
        mount_kind(
            &core,
            &pid,
            &other.display().to_string(),
            Some("coco"),
            Kind::Datasets,
        )
        .await
        .unwrap();
        assert_eq!(
            projectfile::mounts::load(&root).unwrap().datasets["coco"],
            text
        );
        assert_eq!(
            effective(&core, &pid, &root).await.unwrap()["coco"],
            canonical(&other)
        );
        // Unmounting takes the name out of the file only when the file holds what was mounted.
        unmount_kind_for_test(&core, &pid, "coco", Kind::Datasets).await;
        assert!(
            projectfile::mounts::load(&root)
                .unwrap()
                .datasets
                .contains_key("coco"),
            "the file's own entry stays"
        );
    }

    async fn unmount_kind_for_test(core: &Core, pid: &str, name: &str, kind: Kind) {
        let project = core.projects.get(pid).await.unwrap();
        let mounted = kind
            .store(core)
            .list(pid)
            .await
            .unwrap()
            .into_iter()
            .find(|m| m.name == name);
        kind.store(core).unmount(pid, name).await.unwrap();
        if let Some(m) = mounted {
            undeclare(
                core,
                pid,
                Path::new(&project.root_path),
                kind,
                name,
                &m.path,
            )
            .await
            .unwrap();
        }
    }

    #[tokio::test]
    async fn sample_folders_are_a_second_kind_of_mount_in_their_own_file_and_readable_by_notebooks()
    {
        let (core, pid, root, _dir) = setup().await;
        let samples = tempfile::tempdir().unwrap();
        let made = mount_kind(
            &core,
            &pid,
            &samples.path().display().to_string(),
            Some("samples"),
            Kind::Directories,
        )
        .await
        .unwrap();
        assert_eq!(made.name, "samples");
        let files = projectfile::mounts::load(&root).unwrap();
        assert!(files.datasets.is_empty() && files.directories.contains_key("samples"));
        assert!(list_kind(&core, &pid, &root, Kind::Datasets)
            .await
            .unwrap()
            .is_empty());
        assert_eq!(
            effective_directories(&core, &pid, &root).await.unwrap()["samples"],
            canonical(samples.path())
        );
        let policy = crate::access::policy_for(&core, &pid, &root, workers::Role::Notebook, None)
            .await
            .unwrap();
        assert!(policy.readable.contains(&canonical(samples.path())));
        assert!(!policy
            .writable
            .iter()
            .any(|w| w.starts_with(canonical(samples.path()))));
        // Unmounting the folder takes it out of the file too (it holds exactly what was mounted).
        unmount_kind_for_test(&core, &pid, "samples", Kind::Directories).await;
        assert!(projectfile::mounts::load(&root)
            .unwrap()
            .directories
            .is_empty());
    }

    #[tokio::test]
    async fn a_sample_folder_outside_the_project_in_a_file_that_came_from_elsewhere_is_not_usable_until_approved(
    ) {
        let (core, pid, root, _dir) = setup().await;
        std::fs::write(
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"p\", \"mounts\": {\"dir\": [\"/authors/machine/samples\"]}}",
        )
        .unwrap();
        let e = effective_directories(&core, &pid, &root).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::Untrusted);
        assert!(
            e.message
                .contains("sample folders at /authors/machine/samples"),
            "{}",
            e.message
        );
        let fp = crate::manifest::grants_at(&root).unwrap().1.fingerprint();
        crate::manifest::approve(&core, &pid, &root, &fp)
            .await
            .unwrap();
        assert!(effective_directories(&core, &pid, &root)
            .await
            .unwrap()
            .contains_key("samples"));
        // A file that cannot be read is said so, with its name, not read as empty.
        std::fs::write(
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"p\", \"mounts\": {\"dirz\": [\"/x\"]}}",
        )
        .unwrap();
        let e = effective_directories(&core, &pid, &root).await.unwrap_err();
        assert!(e.message.contains("dirz"), "{}", e.message);
    }

    #[tokio::test]
    async fn a_path_is_mounted_once_whatever_it_is_called_or_spelled_like() {
        let (core, pid, root, _dir) = setup().await;
        let data = tempfile::tempdir().unwrap();
        let faces = data.path().join("faces");
        std::fs::create_dir(&faces).unwrap();
        let first = mount_with(&core, &pid, faces.to_str().unwrap(), None)
            .await
            .unwrap();
        // Again, as a training would do each time it starts: the same mount, not a second one.
        let again = mount_with(&core, &pid, faces.to_str().unwrap(), None)
            .await
            .unwrap();
        assert_eq!(again, first);
        // The same folder spelled another way (a link to it, a trailing slash).
        #[cfg(unix)]
        {
            let link = data.path().join("link-to-faces");
            std::os::unix::fs::symlink(&faces, &link).unwrap();
            let through = mount_with(&core, &pid, link.to_str().unwrap(), None)
                .await
                .unwrap();
            assert_eq!(through.name, first.name);
        }
        let slash = format!("{}/", faces.display());
        let with_slash = mount_with(&core, &pid, &slash, None).await.unwrap();
        assert_eq!(with_slash.name, first.name);
        assert_eq!(list_mounts(&core, &pid, &root).await.unwrap().len(), 1);
        // A different folder with the same name is another mount, and gets a numbered name.
        let other = data.path().join("elsewhere/faces");
        std::fs::create_dir_all(&other).unwrap();
        let second = mount_with(&core, &pid, other.to_str().unwrap(), None)
            .await
            .unwrap();
        assert_ne!(second.name, first.name);
        assert_eq!(list_mounts(&core, &pid, &root).await.unwrap().len(), 2);
    }

    #[tokio::test]
    async fn asking_for_another_name_renames_the_mount_instead_of_adding_one() {
        let (core, pid, root, _dir) = setup().await;
        let data = tempfile::tempdir().unwrap();
        let faces = data.path().join("faces");
        std::fs::create_dir(&faces).unwrap();
        mount_with(&core, &pid, faces.to_str().unwrap(), None)
            .await
            .unwrap();
        let renamed = mount_with(&core, &pid, faces.to_str().unwrap(), Some("people"))
            .await
            .unwrap();
        assert_eq!(renamed.name, "people");
        let all = list_mounts(&core, &pid, &root).await.unwrap();
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].name, "people");
    }

    #[tokio::test]
    async fn extra_names_that_earlier_builds_gave_one_folder_are_cleared_away() {
        let (core, pid, root, _dir) = setup().await;
        let data = tempfile::tempdir().unwrap();
        let train = data.path().join("train");
        std::fs::create_dir(&train).unwrap();
        let text = canonical(&train).display().to_string();
        // How an earlier build left it: the one folder under three names, in the app and in the project's file.
        for name in ["train", "train-2", "train-3"] {
            core.datasets.mount(&pid, name, &text).await.unwrap();
            declare(&core, &pid, &root, Kind::Datasets, name, &text)
                .await
                .unwrap();
        }
        // Another folder with the same name stays, as the different data it is.
        let other = data.path().join("x/train");
        std::fs::create_dir_all(&other).unwrap();
        let other_text = canonical(&other).display().to_string();
        core.datasets
            .mount(&pid, "train-4", &other_text)
            .await
            .unwrap();
        // Seen, the listing already shows each path once.
        assert_eq!(list_mounts(&core, &pid, &root).await.unwrap().len(), 2);
        prune_duplicates(&core, &pid, &root, Kind::Datasets)
            .await
            .unwrap();
        let names: Vec<String> = list_mounts(&core, &pid, &root)
            .await
            .unwrap()
            .into_iter()
            .map(|m| m.name)
            .collect();
        assert_eq!(names, ["train", "train-4"]);
        let stored: Vec<String> = core
            .datasets
            .list(&pid)
            .await
            .unwrap()
            .into_iter()
            .map(|m| m.name)
            .collect();
        assert_eq!(stored.len(), 2);
        let spec = projectfile::mounts::load(&root).unwrap();
        assert_eq!(
            spec.datasets.len(),
            1,
            "the file keeps only what it had once"
        );
    }
}
