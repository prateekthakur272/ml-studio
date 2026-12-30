//! The model registry: named, numbered versions of models, kept as copies in the project's registry folder
//! with their hash, stage, tags, notes and the run that made them. The file work is in `crates/registry`, the
//! records in `studio-core`; the logic that joins them is here as plain functions so it is tested without a window.

use std::path::{Path, PathBuf};

use registry::Verdict;
use serde::Deserialize;
use serde_json::{json, Value};
use studio_core::{AppError, Core, ErrorCode, ModelVersion, NewVersion};
use ts_rs::TS;

use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

#[derive(Debug, Clone, Deserialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct RegisterModel {
    pub project_id: String,
    pub name: String,
    /// A model file given by its full path... (one of `path` and `run_id`)
    #[serde(default)]
    #[ts(optional)]
    pub path: Option<String>,
    /// ...or the model a finished training made.
    #[serde(default)]
    #[ts(optional)]
    pub run_id: Option<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub notes: String,
}

pub(crate) fn registry_root(project_root: &str) -> PathBuf {
    Path::new(project_root).join("artifacts").join("models")
}

fn io(message: String) -> AppError {
    AppError::new(ErrorCode::Io, message)
}

/// The file to register and, for a run, what that run measured (its last metrics row).
async fn source_of(
    core: &Core,
    request: &RegisterModel,
) -> Reply<(PathBuf, Option<String>, Value)> {
    match (&request.path, &request.run_id) {
        (Some(_), Some(_)) | (None, None) => Err(AppError::invalid(
            "Give either a model file or a run, not both and not neither.",
        )),
        (Some(path), None) => {
            if !Path::new(path).is_absolute() {
                return Err(AppError::invalid("A model file is given by its full path."));
            }
            Ok((PathBuf::from(path), None, json!({})))
        }
        (None, Some(run_id)) => {
            let run = core.runs.get(run_id).await?;
            if run.project_id != request.project_id {
                return Err(AppError::not_found("That run is not in this project."));
            }
            if !matches!(run.kind.as_str(), "train" | "convert" | "load" | "weights")
                || run.status != "completed"
            {
                return Err(AppError::invalid(
                    "Only the model a completed training, conversion or load made can be registered from a run.",
                ));
            }
            let output = run
                .output
                .ok_or_else(|| AppError::invalid("That run made no model file."))?;
            let last = run
                .metrics
                .as_array()
                .and_then(|rows| rows.last())
                .cloned()
                .unwrap_or_else(|| json!({}));
            Ok((PathBuf::from(output), Some(run.id), last))
        }
    }
}

pub(crate) async fn register_with(core: &Core, request: RegisterModel) -> Reply<ModelVersion> {
    if !registry::valid_name(&request.name) {
        return Err(AppError::invalid(
            "A model name is 1 to 60 letters, digits, spaces, - or _.",
        ));
    }
    let project = core.projects.get(&request.project_id).await?;
    let (source, run_id, metrics) = source_of(core, &request).await?;
    let root = registry_root(&project.root_path);
    let id = format!("mv-{}", &crate::jobs::new_id()[4..]);
    // Copied beside first: the version number is only known once the record exists.
    let incoming = root.join(format!(".incoming-{id}"));
    let stored = registry::store(&source, &incoming).map_err(io)?;
    let created = core
        .models
        .create(NewVersion {
            id: &id,
            project_id: &request.project_id,
            name: &request.name,
            file_name: &stored.file_name,
            sha256: &stored.sha256,
            size_bytes: stored.size as i64,
            tags: &request.tags,
            notes: &request.notes,
            source_run_id: run_id.as_deref(),
            metrics: &metrics,
        })
        .await;
    let version = match created {
        Ok(v) => v,
        Err(e) => {
            let _ = std::fs::remove_dir_all(&incoming);
            return Err(e);
        }
    };
    // The record made the version's folder (with `version.json`); the copied model goes into it.
    let final_dir = registry::version_dir(&root, &version.name, version.version);
    let moved = std::fs::create_dir_all(&final_dir).and_then(|()| {
        for entry in std::fs::read_dir(&incoming)? {
            let entry = entry?;
            std::fs::rename(entry.path(), final_dir.join(entry.file_name()))?;
        }
        std::fs::remove_dir(&incoming)
    });
    if let Err(e) = moved {
        // No record without its file.
        let _ = core.models.delete(&version.id).await;
        let _ = std::fs::remove_dir_all(&incoming);
        let _ = registry::remove(&root, &version.name, version.version);
        return Err(io(format!(
            "The model could not be put in the registry: {e}"
        )));
    }
    Ok(version)
}

pub(crate) fn file_of(project_root: &str, version: &ModelVersion) -> PathBuf {
    registry::version_dir(&registry_root(project_root), &version.name, version.version)
        .join(&version.file_name)
}

pub(crate) async fn delete_with(core: &Core, project_root: &str, id: &str) -> Reply<()> {
    // The record goes first: it refuses a version that is in production, and then nothing is touched.
    let version = core.models.delete(id).await?;
    registry::remove(&registry_root(project_root), &version.name, version.version).map_err(|e| {
        io(format!(
            "The version was removed from the list, but its files could not be: {e}"
        ))
    })
}

async fn project_root(state: &AppState, project_id: &str) -> Reply<String> {
    Ok(state.core.projects.get(project_id).await?.root_path)
}

pub async fn model_register(app: &App, request: RegisterModel) -> Reply<ModelVersion> {
    let state = app.state();
    register_with(&state.core, request).await
}

pub async fn model_list(app: &App, project_id: String) -> Reply<Vec<ModelVersion>> {
    let state = app.state();
    state.core.models.list(&project_id).await
}

pub async fn model_set_stage(app: &App, id: String, stage: String) -> Reply<ModelVersion> {
    let state = app.state();
    state.core.models.set_stage(&id, &stage).await
}

pub async fn model_update(
    app: &App,
    id: String,
    tags: Vec<String>,
    notes: String,
) -> Reply<ModelVersion> {
    let state = app.state();
    state.core.models.update(&id, &tags, &notes).await
}

pub async fn model_delete(app: &App, id: String) -> Reply<()> {
    let state = app.state();
    let version = state.core.models.get(&id).await?;
    let root = project_root(state, &version.project_id).await?;
    delete_with(&state.core, &root, &id).await
}

/// Reads the stored file again and compares it with the hash recorded when it was registered.
pub async fn model_verify(app: &App, id: String) -> Reply<Verdict> {
    let state = app.state();
    let version = state.core.models.get(&id).await?;
    let root = project_root(state, &version.project_id).await?;
    let file = file_of(&root, &version);
    let sha = version.sha256.clone();
    tokio::task::spawn_blocking(move || registry::verify(&file, &sha))
        .await
        .map_err(|e| AppError::new(ErrorCode::Internal, "The check failed.").with_details(e))?
        .map_err(io)
}

/// The registered file's full path, to use as a model in the playground, an evaluation or a workflow.
pub async fn model_file_path(app: &App, id: String) -> Reply<String> {
    let state = app.state();
    let version = state.core.models.get(&id).await?;
    let root = project_root(state, &version.project_id).await?;
    Ok(file_of(&root, &version).display().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    async fn setup() -> (Core, String, String, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let root = dir.path().to_str().unwrap().to_string();
        let project = core.projects.create("p", &root).await.unwrap();
        (core, project.id, root, dir)
    }

    fn request(
        project_id: &str,
        name: &str,
        path: Option<&Path>,
        run_id: Option<&str>,
    ) -> RegisterModel {
        RegisterModel {
            project_id: project_id.into(),
            name: name.into(),
            path: path.map(|p| p.display().to_string()),
            run_id: run_id.map(String::from),
            tags: vec![],
            notes: String::new(),
        }
    }

    #[tokio::test]
    async fn a_file_is_registered_as_a_copy_and_versions_count_up() {
        let (core, pid, root, dir) = setup().await;
        let model = dir.path().join("m.onnx");
        std::fs::write(&model, "one").unwrap();
        let v1 = register_with(&core, request(&pid, "cls", Some(&model), None))
            .await
            .unwrap();
        std::fs::write(&model, "two!").unwrap();
        let v2 = register_with(&core, request(&pid, "cls", Some(&model), None))
            .await
            .unwrap();
        assert_eq!((v1.version, v2.version), (1, 2));
        assert_eq!(
            std::fs::read_to_string(file_of(&root, &v1)).unwrap(),
            "one",
            "v1 kept its content"
        );
        assert_eq!(
            std::fs::read_to_string(file_of(&root, &v2)).unwrap(),
            "two!"
        );
        assert_ne!(v1.sha256, v2.sha256);
        assert!(std::fs::read_dir(registry_root(&root)).unwrap().all(|e| !e
            .unwrap()
            .file_name()
            .to_string_lossy()
            .starts_with(".incoming")));
    }

    #[tokio::test]
    async fn a_finished_training_is_registered_with_its_numbers_and_other_runs_are_refused() {
        let (core, pid, _root, dir) = setup().await;
        let out = dir.path().join("models/classifier.onnx");
        std::fs::create_dir_all(out.parent().unwrap()).unwrap();
        std::fs::write(&out, "weights").unwrap();
        let make = |id: &'static str, kind: &'static str| {
            let core = core.clone();
            let pid = pid.clone();
            async move {
                core.runs
                    .create(studio_core::NewRun {
                        id,
                        project_id: &pid,
                        kind,
                        name: id,
                        config: &json!({}),
                        resumed_from: None,
                    })
                    .await
                    .unwrap();
                let run = core.runs.get(id).await.unwrap();
                std::fs::write(
                    std::path::Path::new(&run.run_dir).join("metrics.jsonl"),
                    format!(
                        "{}\n{}\n",
                        json!({"epoch": 1, "val_acc": 0.5}),
                        json!({"epoch": 2, "val_acc": 0.8})
                    ),
                )
                .unwrap();
            }
        };
        make("t1", "train").await;
        make("e1", "evaluate").await;
        make("t2", "train").await;
        let out_s = out.display().to_string();
        core.runs
            .finish("t1", "completed", Some(&out_s), None, &json!({}))
            .await
            .unwrap();
        core.runs
            .finish("e1", "completed", Some(&out_s), None, &json!({}))
            .await
            .unwrap();
        // t2 is still running.
        let v = register_with(&core, request(&pid, "from-run", None, Some("t1")))
            .await
            .unwrap();
        assert_eq!(v.source_run_id.as_deref(), Some("t1"));
        assert_eq!(v.metrics["val_acc"], 0.8, "the last row");
        for (run, why) in [
            ("e1", "completed training"),
            ("t2", "completed training"),
            ("nope", "does not exist"),
        ] {
            let e = register_with(&core, request(&pid, "x", None, Some(run)))
                .await
                .unwrap_err();
            assert!(
                matches!(e.code, ErrorCode::InvalidRequest | ErrorCode::NotFound),
                "{run}: {why}: {e:?}"
            );
        }
    }

    #[tokio::test]
    async fn bad_requests_leave_nothing_behind() {
        let (core, pid, root, dir) = setup().await;
        let model = dir.path().join("m.onnx");
        std::fs::write(&model, "x").unwrap();
        let code = |r: Reply<ModelVersion>| r.unwrap_err().code;
        assert_eq!(
            code(register_with(&core, request(&pid, "../x", Some(&model), None)).await),
            ErrorCode::InvalidRequest
        );
        assert_eq!(
            code(register_with(&core, request(&pid, "ok", None, None)).await),
            ErrorCode::InvalidRequest
        );
        assert_eq!(
            code(register_with(&core, request(&pid, "ok", Some(&model), Some("r"))).await),
            ErrorCode::InvalidRequest
        );
        let mut rel = request(&pid, "ok", None, None);
        rel.path = Some("m.onnx".into());
        assert_eq!(
            code(register_with(&core, rel).await),
            ErrorCode::InvalidRequest
        );
        assert_eq!(
            code(register_with(&core, request(&pid, "ok", Some(dir.path()), None)).await),
            ErrorCode::Io
        );
        let mut tags = request(&pid, "ok", Some(&model), None);
        tags.tags = vec!["bad tag".into()];
        assert_eq!(
            code(register_with(&core, tags).await),
            ErrorCode::InvalidRequest
        );
        assert!(core.models.list(&pid).await.unwrap().is_empty());
        let leftovers = std::fs::read_dir(registry_root(&root))
            .map(|d| d.count())
            .unwrap_or(0);
        assert_eq!(leftovers, 0, "no half copies");
    }

    #[tokio::test]
    async fn deleting_removes_record_and_files_but_not_a_version_in_production() {
        let (core, pid, root, dir) = setup().await;
        let model = dir.path().join("m.onnx");
        std::fs::write(&model, "x").unwrap();
        let v = register_with(&core, request(&pid, "cls", Some(&model), None))
            .await
            .unwrap();
        core.models.set_stage(&v.id, "production").await.unwrap();
        let file = file_of(&root, &v);
        assert_eq!(
            delete_with(&core, &root, &v.id).await.unwrap_err().code,
            ErrorCode::InvalidRequest
        );
        assert!(file.is_file(), "a refused delete touches nothing");
        core.models.set_stage(&v.id, "archived").await.unwrap();
        delete_with(&core, &root, &v.id).await.unwrap();
        assert!(!file.exists());
        // Only the model's counter stays, so the number is never given again.
        let left: Vec<_> = std::fs::read_dir(registry_root(&root).join("cls"))
            .unwrap()
            .flatten()
            .map(|e| e.file_name().to_string_lossy().to_string())
            .collect();
        assert_eq!(left, vec!["model.json".to_string()]);
        assert!(core.models.list(&pid).await.unwrap().is_empty());
    }

    #[tokio::test]
    async fn a_registered_file_that_changed_or_went_is_found() {
        let (core, pid, root, dir) = setup().await;
        let model = dir.path().join("m.onnx");
        std::fs::write(&model, "x").unwrap();
        let v = register_with(&core, request(&pid, "cls", Some(&model), None))
            .await
            .unwrap();
        let file = file_of(&root, &v);
        assert_eq!(registry::verify(&file, &v.sha256).unwrap(), Verdict::Intact);
        std::fs::write(&file, "y").unwrap();
        assert!(matches!(
            registry::verify(&file, &v.sha256).unwrap(),
            Verdict::Changed { .. }
        ));
        std::fs::remove_file(&file).unwrap();
        assert_eq!(
            registry::verify(&file, &v.sha256).unwrap(),
            Verdict::Missing
        );
    }
}
