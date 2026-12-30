//! The model and weight files of a project. `projectspec.json` lists them (`artifacts.models`, `artifacts.weights`: paths
//! inside the project, relative to it) and `artifacts/` holds the files. The list says which files are the project's: a file
//! in `artifacts/models` or `artifacts/weights` that is not listed is shown as unlisted, with the way to add it.
//!
//! The app keeps the lists in step: a model that is imported, made by a training or a conversion, renamed or deleted changes
//! its entry. Registered versions (`artifacts/models/<model>/v<n>/`) are the registry's records, not listed here.

use std::path::{Component, Path, PathBuf};

use projectfile::{ArtifactsSection, Manifest};
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;

use crate::App;

type Reply<T> = Result<T, AppError>;

/// What a file must end in to be listed as a model or weights.
pub const EXTENSIONS: [&str; 14] = [
    "onnx",
    "safetensors",
    "pt",
    "pth",
    "ckpt",
    "bin",
    "tflite",
    "gguf",
    "npz",
    "npy",
    "h5",
    "keras",
    "pb",
    "mlmodel",
];

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ArtifactEntry {
    /// Relative to the project, with `/`.
    pub path: String,
    /// `models` or `weights`.
    pub kind: String,
    pub name: String,
    /// Whether the file is there.
    pub exists: bool,
    #[ts(type = "number")]
    pub size_bytes: u64,
    #[ts(type = "number")]
    pub modified_at: i64,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ArtifactList {
    pub models: Vec<ArtifactEntry>,
    pub weights: Vec<ArtifactEntry>,
    /// Files in `artifacts/models` or `artifacts/weights` that the lists do not name.
    pub unlisted: Vec<ArtifactEntry>,
}

fn kind_check(kind: &str) -> Reply<()> {
    if matches!(kind, "models" | "weights") {
        Ok(())
    } else {
        Err(AppError::invalid("A file is a model or weights."))
    }
}

fn model_extension(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| EXTENSIONS.contains(&e.to_lowercase().as_str()))
}

/// A path inside the project, folded and written with `/`; an error when it leaves the project or is not under `artifacts/`.
fn normal(rel: &str) -> Reply<String> {
    let path = Path::new(rel);
    if path.is_absolute() || rel.contains('\0') {
        return Err(AppError::invalid(
            "An artifact is a path inside the project.",
        ));
    }
    let mut parts: Vec<String> = vec![];
    for c in path.components() {
        match c {
            Component::Normal(p) => parts.push(p.to_string_lossy().to_string()),
            Component::CurDir => {}
            _ => {
                return Err(AppError::invalid(
                    "An artifact is a path inside the project.",
                ))
            }
        }
    }
    if parts.len() < 2 || parts[0] != "artifacts" {
        return Err(AppError::invalid(
            "An artifact is a file in the project's `artifacts` folder.",
        ));
    }
    Ok(parts.join("/"))
}

fn entry(root: &Path, kind: &str, rel: &str) -> ArtifactEntry {
    let file = root.join(rel);
    let meta = std::fs::metadata(&file).ok().filter(|m| m.is_file());
    ArtifactEntry {
        path: rel.to_string(),
        kind: kind.to_string(),
        name: file
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .unwrap_or_default(),
        exists: meta.is_some(),
        size_bytes: meta.as_ref().map(|m| m.len()).unwrap_or(0),
        modified_at: meta
            .and_then(|m| m.modified().ok())
            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0),
    }
}

/// A folder with no project file gets one (named by its folder), so there is somewhere to keep the lists.
fn ensure_spec(root: &Path) -> Reply<()> {
    if projectfile::load(root)
        .map_err(|e| AppError::invalid(e.to_string()))?
        .is_none()
    {
        let name = root
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .filter(|n| !n.trim().is_empty())
            .unwrap_or_else(|| "Project".into());
        projectfile::create(root, &Manifest::new(&name))
            .map_err(|e| AppError::invalid(e.to_string()))?;
    }
    Ok(())
}

fn change(root: &Path, apply: impl FnOnce(&mut ArtifactsSection)) -> Reply<()> {
    ensure_spec(root)?;
    projectfile::update(root, |m| {
        let mut section = m.artifacts.take().unwrap_or_default();
        apply(&mut section);
        m.artifacts = (!section.is_empty()).then_some(section);
    })
    .map(|_| ())
    .map_err(|e| AppError::invalid(e.message))
}

fn unlisted_in(root: &Path, listed: &[String]) -> Vec<ArtifactEntry> {
    let mut out = vec![];
    for kind in ["models", "weights"] {
        let dir = root.join("artifacts").join(kind);
        let Ok(entries) = std::fs::read_dir(&dir) else {
            continue;
        };
        let mut found: Vec<PathBuf> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| {
                p.is_file()
                    && !p
                        .file_name()
                        .is_some_and(|n| n.to_string_lossy().starts_with('.'))
                    && model_extension(p)
            })
            .collect();
        found.sort();
        for path in found {
            let rel = format!(
                "artifacts/{kind}/{}",
                path.file_name().unwrap_or_default().to_string_lossy()
            );
            if !listed.contains(&rel) {
                out.push(entry(root, kind, &rel));
            }
        }
    }
    out
}

pub(crate) fn list_in(root: &Path) -> Reply<ArtifactList> {
    let section = projectfile::load(root)
        .map_err(|e| AppError::invalid(e.to_string()))?
        .and_then(|m| m.artifacts)
        .unwrap_or_default();
    let listed: Vec<String> = section
        .models
        .iter()
        .chain(&section.weights)
        .map(|p| p.trim_start_matches("./").to_string())
        .collect();
    let make = |kind: &str, list: &[String]| -> Vec<ArtifactEntry> {
        list.iter()
            .map(|p| entry(root, kind, p.trim_start_matches("./")))
            .collect()
    };
    Ok(ArtifactList {
        models: make("models", &section.models),
        weights: make("weights", &section.weights),
        unlisted: unlisted_in(root, &listed),
    })
}

/// Lists a file that is in the project's `artifacts` folder.
pub(crate) fn add_in(root: &Path, kind: &str, rel: &str) -> Reply<ArtifactEntry> {
    kind_check(kind)?;
    let rel = normal(rel)?;
    if !root.join(&rel).is_file() {
        return Err(AppError::not_found("That file is not in the project."));
    }
    change(root, |section| {
        // A file is a model or weights, not both.
        section.models.retain(|p| p != &rel);
        section.weights.retain(|p| p != &rel);
        let list = if kind == "models" {
            &mut section.models
        } else {
            &mut section.weights
        };
        list.push(rel.clone());
    })?;
    Ok(entry(root, kind, &rel))
}

/// Takes the file off the lists. The file stays where it is (it is then unlisted).
pub(crate) fn remove_in(root: &Path, rel: &str) -> Reply<()> {
    let rel = normal(rel)?;
    change(root, |section| {
        section.models.retain(|p| p != &rel);
        section.weights.retain(|p| p != &rel);
    })
}

/// Deletes the file and takes it off the lists.
pub(crate) fn delete_in(root: &Path, rel: &str) -> Reply<()> {
    let rel = normal(rel)?;
    match std::fs::remove_file(root.join(&rel)) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(e) => {
            return Err(
                AppError::new(ErrorCode::Io, "The file could not be deleted.").with_details(e),
            )
        }
    }
    remove_in(root, &rel)
}

/// Gives the file another name in its folder (it keeps its extension when the new name has none) and changes its entry.
pub(crate) fn rename_in(root: &Path, rel: &str, new_name: &str) -> Reply<ArtifactEntry> {
    let rel = normal(rel)?;
    let from = root.join(&rel);
    if !from.is_file() {
        return Err(AppError::not_found("That file is not in the project."));
    }
    let mut name: String = new_name
        .trim()
        .chars()
        .map(|c| {
            if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') || c.is_control() {
                '-'
            } else {
                c
            }
        })
        .collect();
    name = name.trim_start_matches('.').to_string();
    if name.is_empty() || name.len() > 120 {
        return Err(AppError::invalid("A file name is 1 to 120 characters."));
    }
    if !model_extension(Path::new(&name)) {
        if let Some(ext) = from.extension() {
            name = format!("{name}.{}", ext.to_string_lossy());
        }
    }
    let target = from.with_file_name(&name);
    if target == from {
        return Ok(entry(root, kind_of(&rel), &rel));
    }
    if target.exists() {
        return Err(AppError::new(
            ErrorCode::AlreadyExists,
            format!("A file named \"{name}\" is already there."),
        ));
    }
    std::fs::rename(&from, &target).map_err(|e| {
        AppError::new(ErrorCode::Io, "The file could not be renamed.").with_details(e)
    })?;
    let parent = Path::new(&rel).parent().unwrap_or(Path::new(""));
    let new_rel = parent.join(&name).to_string_lossy().replace('\\', "/");
    let kind = kind_of(&rel);
    let listed = projectfile::load(root)
        .ok()
        .flatten()
        .and_then(|m| m.artifacts)
        .unwrap_or_default();
    let in_models = listed.models.contains(&rel);
    let in_weights = listed.weights.contains(&rel);
    change(root, |section| {
        for (list, was) in [
            (&mut section.models, in_models),
            (&mut section.weights, in_weights),
        ] {
            if was {
                list.retain(|p| p != &rel);
                list.push(new_rel.clone());
            }
        }
    })?;
    Ok(entry(
        root,
        if in_weights {
            "weights"
        } else if in_models {
            "models"
        } else {
            kind
        },
        &new_rel,
    ))
}

fn kind_of(rel: &str) -> &'static str {
    if rel.starts_with("artifacts/weights/") {
        "weights"
    } else {
        "models"
    }
}

/// A file a run made: when it is in the project's `artifacts` folders it is listed (models in `artifacts/models`, weights in
/// `artifacts/weights`); anything else is left alone.
pub(crate) fn add_output(root: &Path, path: &Path) {
    let Ok(rel) = path.strip_prefix(root) else {
        return;
    };
    let rel = rel.to_string_lossy().replace('\\', "/");
    if !(rel.starts_with("artifacts/models/") || rel.starts_with("artifacts/weights/"))
        || !model_extension(path)
        || !path.is_file()
    {
        return;
    }
    if let Err(error) = add_in(root, kind_of(&rel), &rel) {
        tracing::warn!(%error, "a model a run made was not listed in the project file");
    }
}

async fn root_of(app: &App, project_id: &str) -> Reply<PathBuf> {
    let project = app.state().core.projects.get(project_id).await?;
    Ok(PathBuf::from(project.root_path))
}

/// The project's models and weights as the project file lists them, and the files in `artifacts` it does not list.
pub async fn artifact_list(app: &App, project_id: String) -> Reply<ArtifactList> {
    list_in(&root_of(app, &project_id).await?)
}

/// Lists a file in the project's `artifacts` folder as a model or as weights.
pub async fn artifact_add(
    app: &App,
    project_id: String,
    kind: String,
    path: String,
) -> Reply<ArtifactEntry> {
    add_in(&root_of(app, &project_id).await?, &kind, &path)
}

/// Takes a file off the lists (it stays in the folder, unlisted).
pub async fn artifact_remove(app: &App, project_id: String, path: String) -> Reply<()> {
    remove_in(&root_of(app, &project_id).await?, &path)
}

/// Deletes a model or weights file from the project, and its entry.
pub async fn artifact_delete(app: &App, project_id: String, path: String) -> Reply<()> {
    delete_in(&root_of(app, &project_id).await?, &path)
}

/// Gives a file another name in its folder.
pub async fn artifact_rename(
    app: &App,
    project_id: String,
    path: String,
    name: String,
) -> Reply<ArtifactEntry> {
    rename_in(&root_of(app, &project_id).await?, &path, &name)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn project() -> tempfile::TempDir {
        let dir = tempfile::tempdir().unwrap();
        projectfile::init(dir.path(), "p").unwrap();
        dir
    }

    fn file(root: &Path, rel: &str) {
        let path = root.join(rel);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, "x").unwrap();
    }

    #[test]
    fn a_file_is_a_model_of_the_project_only_when_the_spec_lists_it() {
        let dir = project();
        let root = dir.path().join("p");
        file(&root, "artifacts/models/net.onnx");
        file(&root, "artifacts/weights/w.safetensors");
        file(&root, "artifacts/models/notes.txt");
        let found = list_in(&root).unwrap();
        assert!(found.models.is_empty() && found.weights.is_empty());
        assert_eq!(
            found
                .unlisted
                .iter()
                .map(|e| e.path.as_str())
                .collect::<Vec<_>>(),
            [
                "artifacts/models/net.onnx",
                "artifacts/weights/w.safetensors"
            ],
            "only model files, and not .gitkeep or notes"
        );
        let added = add_in(&root, "models", "./artifacts/models/net.onnx").unwrap();
        assert_eq!(
            (added.path.as_str(), added.exists),
            ("artifacts/models/net.onnx", true)
        );
        add_in(&root, "weights", "artifacts/weights/w.safetensors").unwrap();
        add_in(&root, "models", "artifacts/models/net.onnx").unwrap();
        let found = list_in(&root).unwrap();
        assert_eq!(found.models.len(), 1, "once");
        assert_eq!(found.weights[0].name, "w.safetensors");
        assert!(found.unlisted.is_empty());
        let text = std::fs::read_to_string(root.join("projectspec.json")).unwrap();
        assert!(
            text.contains("\"artifacts\"") && text.contains("artifacts/models/net.onnx"),
            "{text}"
        );
    }

    #[test]
    fn paths_must_be_files_inside_the_artifacts_folder() {
        let dir = project();
        let root = dir.path().join("p");
        file(&root, "outside.onnx");
        file(&root, "artifacts/models/a.onnx");
        for bad in [
            "outside.onnx",
            "../x.onnx",
            "/etc/passwd",
            "artifacts",
            "artifacts/../outside.onnx",
        ] {
            assert!(add_in(&root, "models", bad).is_err(), "{bad}");
        }
        assert_eq!(
            add_in(&root, "models", "artifacts/models/missing.onnx")
                .unwrap_err()
                .code,
            ErrorCode::NotFound
        );
        assert!(add_in(&root, "datasets", "artifacts/models/a.onnx").is_err());
        // A list in the file that names something else is a mistake that is said, not skipped.
        std::fs::write(
            root.join("projectspec.json"),
            r#"{"version": 1, "name": "p", "artifacts": {"models": ["../outside.onnx"]}}"#,
        )
        .unwrap();
        assert!(list_in(&root)
            .unwrap_err()
            .message
            .contains("inside the project"));
    }

    #[test]
    fn a_listed_file_that_is_gone_is_shown_as_missing() {
        let dir = project();
        let root = dir.path().join("p");
        file(&root, "artifacts/models/a.onnx");
        add_in(&root, "models", "artifacts/models/a.onnx").unwrap();
        std::fs::remove_file(root.join("artifacts/models/a.onnx")).unwrap();
        let found = list_in(&root).unwrap();
        assert!(!found.models[0].exists);
    }

    #[test]
    fn renaming_and_deleting_keep_the_list_in_step() {
        let dir = project();
        let root = dir.path().join("p");
        file(&root, "artifacts/models/a.onnx");
        file(&root, "artifacts/models/b.onnx");
        add_in(&root, "models", "artifacts/models/a.onnx").unwrap();
        add_in(&root, "models", "artifacts/models/b.onnx").unwrap();
        let renamed = rename_in(&root, "artifacts/models/a.onnx", "Pets classifier").unwrap();
        assert_eq!(renamed.path, "artifacts/models/Pets classifier.onnx");
        assert!(root.join("artifacts/models/Pets classifier.onnx").is_file());
        assert!(!root.join("artifacts/models/a.onnx").exists());
        let paths: Vec<_> = list_in(&root)
            .unwrap()
            .models
            .into_iter()
            .map(|e| e.path)
            .collect();
        assert_eq!(
            paths,
            [
                "artifacts/models/b.onnx",
                "artifacts/models/Pets classifier.onnx"
            ]
        );
        assert_eq!(
            rename_in(&root, "artifacts/models/b.onnx", "Pets classifier")
                .unwrap_err()
                .code,
            ErrorCode::AlreadyExists
        );
        assert!(
            rename_in(&root, "artifacts/models/b.onnx", "../escape").is_ok(),
            "separators become -"
        );
        assert!(
            root.join("artifacts/models/..-escape.onnx").exists()
                || root.join("artifacts/models/--escape.onnx").exists()
                || std::fs::read_dir(root.join("artifacts/models"))
                    .unwrap()
                    .flatten()
                    .any(|e| e.file_name().to_string_lossy().contains("escape"))
        );
        delete_in(&root, "artifacts/models/Pets classifier.onnx").unwrap();
        assert!(!root.join("artifacts/models/Pets classifier.onnx").exists());
        let found = list_in(&root).unwrap();
        assert!(found
            .models
            .iter()
            .all(|e| e.name != "Pets classifier.onnx"));
        remove_in(&root, found.models[0].path.as_str()).unwrap();
        assert!(list_in(&root).unwrap().models.is_empty());
        assert!(
            std::fs::read_to_string(root.join("projectspec.json"))
                .unwrap()
                .find("artifacts\"")
                .is_none(),
            "an empty list is not kept"
        );
    }

    #[test]
    fn what_a_run_makes_in_the_artifacts_folder_is_listed_and_nothing_else() {
        let dir = project();
        let root = dir.path().join("p");
        file(&root, "artifacts/models/trained.onnx");
        file(&root, "artifacts/weights/w.safetensors");
        file(&root, "elsewhere/out.onnx");
        add_output(&root, &root.join("artifacts/models/trained.onnx"));
        add_output(&root, &root.join("artifacts/weights/w.safetensors"));
        add_output(&root, &root.join("elsewhere/out.onnx"));
        add_output(&root, Path::new("/somewhere/else.onnx"));
        let found = list_in(&root).unwrap();
        assert_eq!(found.models.len(), 1);
        assert_eq!(found.weights.len(), 1);
    }
}
