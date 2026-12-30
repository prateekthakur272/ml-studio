//! The model registry's records, in the registry's own folders: `artifacts/models/<model>/model.json` (the counter that only goes up,
//! and which version is in production) and `artifacts/models/<model>/v<n>/version.json` (the file, its hash, stage, tags, notes,
//! the run it came from and the numbers it had then). Moving the production pointer is one write, so there is never
//! none-or-two in production.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::files::{self, now, Problem};
use crate::project_files::ProjectFiles;

pub const STAGES: [&str; 4] = ["none", "staging", "production", "archived"];
const MAX_TAGS: usize = 10;
const REGISTRY: &str = "artifacts/models";
const MODEL_FILE: &str = "model.json";
const VERSION_FILE: &str = "version.json";

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ModelVersion {
    pub id: String,
    pub project_id: String,
    pub name: String,
    #[ts(type = "number")]
    pub version: i64,
    pub file_name: String,
    pub sha256: String,
    #[ts(type = "number")]
    pub size_bytes: i64,
    /// `none`, `staging`, `production` or `archived`. At most one version of a name is in production.
    pub stage: String,
    pub tags: Vec<String>,
    pub notes: String,
    pub source_run_id: Option<String>,
    /// The numbers the source run had when registered (the last metrics row), as they were.
    #[ts(type = "Record<string, unknown>")]
    pub metrics: Value,
    #[ts(type = "number")]
    pub created_at: i64,
}

pub struct NewVersion<'a> {
    pub id: &'a str,
    pub project_id: &'a str,
    pub name: &'a str,
    pub file_name: &'a str,
    pub sha256: &'a str,
    pub size_bytes: i64,
    pub tags: &'a [String],
    pub notes: &'a str,
    pub source_run_id: Option<&'a str>,
    pub metrics: &'a Value,
}

fn check_tags(tags: &[String]) -> Result<()> {
    let ok = |t: &String| {
        !t.is_empty()
            && t.len() <= 30
            && t.chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.'))
    };
    if tags.len() > MAX_TAGS || !tags.iter().all(ok) {
        return Err(AppError::invalid(
            "Tags are up to 10 words of letters, digits, - _ or . (30 characters at most).",
        ));
    }
    let mut seen = std::collections::HashSet::new();
    if !tags.iter().all(|t| seen.insert(t)) {
        return Err(AppError::invalid("A tag is given once."));
    }
    Ok(())
}

fn check_notes(notes: &str) -> Result<()> {
    if notes.len() > 4000 {
        return Err(AppError::invalid("Notes are at most 4000 characters."));
    }
    Ok(())
}

/// `artifacts/models/<model>/model.json`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct ModelRecord {
    version: u32,
    /// The highest version number given; the next one is above it, also after a version was deleted.
    last_version: i64,
    /// The id of the version in production, if any.
    production: Option<String>,
}

/// `artifacts/models/<model>/v<n>/version.json`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct VersionRecord {
    version: u32,
    id: String,
    name: String,
    number: i64,
    file_name: String,
    sha256: String,
    size_bytes: i64,
    /// `none`, `staging` or `archived`; production is the model's pointer.
    stage: String,
    #[serde(default)]
    tags: Vec<String>,
    #[serde(default)]
    notes: String,
    #[serde(default)]
    source_run_id: Option<String>,
    #[serde(default)]
    metrics: Value,
    created_at: i64,
}

/// A model name is a folder name: no separators, no leading dot.
fn valid_model_name(name: &str) -> bool {
    !name.trim().is_empty()
        && name.len() <= 80
        && !name.starts_with('.')
        && name != "."
        && !name.contains(['/', '\\', '\0'])
        && !name.chars().any(|c| c.is_control())
}

fn model_dir(root: &Path, name: &str) -> PathBuf {
    root.join(REGISTRY).join(name)
}

fn version_dir(root: &Path, name: &str, number: i64) -> PathBuf {
    model_dir(root, name).join(format!("v{number}"))
}

fn read_model(root: &Path, name: &str) -> ModelRecord {
    files::read_json(&model_dir(root, name).join(MODEL_FILE))
        .ok()
        .flatten()
        .unwrap_or_default()
}

/// Every readable version of every model in the project.
fn all_versions(root: &Path) -> Vec<(VersionRecord, ModelRecord)> {
    let mut out = vec![];
    for model in files::subdirs(&root.join(REGISTRY)) {
        let Some(name) = model.file_name().map(|n| n.to_string_lossy().to_string()) else {
            continue;
        };
        let record = read_model(root, &name);
        for dir in files::subdirs(&model) {
            let path = dir.join(VERSION_FILE);
            if !path.is_file() {
                continue;
            }
            match files::read_json::<VersionRecord>(&path) {
                Ok(Some(version)) => out.push((version, record.clone())),
                Ok(None) => {}
                Err(error) => tracing::warn!(%error, "a model version record was skipped"),
            }
        }
    }
    out
}

fn assemble(project_id: &str, v: VersionRecord, model: &ModelRecord) -> ModelVersion {
    let stage = if model.production.as_deref() == Some(v.id.as_str()) {
        "production".to_string()
    } else if v.stage == "production" {
        "archived".to_string()
    } else {
        v.stage
    };
    ModelVersion {
        id: v.id,
        project_id: project_id.to_string(),
        name: v.name,
        version: v.number,
        file_name: v.file_name,
        sha256: v.sha256,
        size_bytes: v.size_bytes,
        stage,
        tags: v.tags,
        notes: v.notes,
        source_run_id: v.source_run_id,
        metrics: v.metrics,
        created_at: v.created_at,
    }
}

/// What is wrong in the registry: records that cannot be read, versions whose model file is gone, and model files that
/// have no record.
pub(crate) fn check(root: &Path) -> Vec<Problem> {
    let mut out = vec![];
    let mut problem = |path: &Path, message: String| {
        out.push(Problem {
            path: path.to_string_lossy().to_string(),
            message,
        })
    };
    for model in files::subdirs(&root.join(REGISTRY)) {
        let model_file = model.join(MODEL_FILE);
        if let Err(error) = files::read_json::<ModelRecord>(&model_file) {
            problem(&model_file, error.details.unwrap_or(error.message));
        }
        for dir in files::subdirs(&model) {
            let path = dir.join(VERSION_FILE);
            if path.is_file() {
                match files::read_json::<VersionRecord>(&path) {
                    Ok(Some(version)) if !dir.join(&version.file_name).is_file() => problem(
                        &path,
                        format!("The model file {} is missing.", version.file_name),
                    ),
                    Ok(_) => {}
                    Err(error) => problem(&path, error.details.unwrap_or(error.message)),
                }
            } else if std::fs::read_dir(&dir).is_ok_and(|mut d| d.next().is_some()) {
                problem(&dir, "This version has files but no version.json.".into());
            }
        }
    }
    out
}

#[derive(Clone)]
pub struct ModelVersions {
    files: ProjectFiles,
}

impl ModelVersions {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    async fn locate(&self, id: &str) -> Result<(String, PathBuf, VersionRecord, ModelRecord)> {
        let gone = || AppError::not_found("That model version does not exist.");
        if !files::safe_id(id) {
            return Err(gone());
        }
        let (project_id, root) = self
            .files
            .find(|root| all_versions(root).iter().any(|(v, _)| v.id == id))
            .await
            .map_err(|_| gone())?;
        let (version, model) = all_versions(&root)
            .into_iter()
            .find(|(v, _)| v.id == id)
            .ok_or_else(gone)?;
        Ok((project_id, root, version, model))
    }

    /// Records a new version of `name`, numbered by a counter that only goes up: a number is never given to two
    /// different files, also after its version was deleted. The version's folder (`artifacts/models/<name>/v<n>/`) is made
    /// here; the caller puts the model's file in it.
    pub async fn create(&self, new: NewVersion<'_>) -> Result<ModelVersion> {
        check_tags(new.tags)?;
        check_notes(new.notes)?;
        if !valid_model_name(new.name) {
            return Err(AppError::invalid("That is not a name for a model."));
        }
        if !files::safe_id(new.id) {
            return Err(AppError::invalid(
                "A version id is letters, digits, - or _.",
            ));
        }
        let root = self.files.root_of(new.project_id).await?;
        let _guard = self.files.guard().await;
        let mut model = read_model(&root, new.name);
        // A clone may have the folders without the counter: never go below what is there.
        let highest = all_versions(&root)
            .into_iter()
            .filter(|(v, _)| v.name == new.name)
            .map(|(v, _)| v.number)
            .max()
            .unwrap_or(0);
        let number = model.last_version.max(highest) + 1;
        model.version = 1;
        model.last_version = number;
        files::write_json(&model_dir(&root, new.name).join(MODEL_FILE), &model)?;
        let record = VersionRecord {
            version: 1,
            id: new.id.to_string(),
            name: new.name.to_string(),
            number,
            file_name: new.file_name.to_string(),
            sha256: new.sha256.to_string(),
            size_bytes: new.size_bytes,
            stage: "none".into(),
            tags: new.tags.to_vec(),
            notes: new.notes.to_string(),
            source_run_id: new.source_run_id.map(String::from),
            metrics: new.metrics.clone(),
            created_at: now(),
        };
        files::write_json(
            &version_dir(&root, new.name, number).join(VERSION_FILE),
            &record,
        )?;
        Ok(assemble(new.project_id, record, &model))
    }

    pub async fn get(&self, id: &str) -> Result<ModelVersion> {
        let (project_id, _, version, model) = self.locate(id).await?;
        Ok(assemble(&project_id, version, &model))
    }

    /// By name, newest version first within a name.
    pub async fn list(&self, project_id: &str) -> Result<Vec<ModelVersion>> {
        let root = self.files.root_of(project_id).await?;
        let mut out: Vec<ModelVersion> = all_versions(&root)
            .into_iter()
            .map(|(v, m)| assemble(project_id, v, &m))
            .collect();
        out.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then(b.version.cmp(&a.version))
        });
        Ok(out)
    }

    /// Moves a version to a stage. Putting one in production archives the version that was there: the model's pointer moves
    /// in one write, so there is never none-or-two in between.
    pub async fn set_stage(&self, id: &str, stage: &str) -> Result<ModelVersion> {
        if !STAGES.contains(&stage) {
            return Err(AppError::invalid(
                "A stage is none, staging, production or archived.",
            ));
        }
        let (project_id, root, mut version, mut model) = self.locate(id).await?;
        let _guard = self.files.guard().await;
        let model_path = model_dir(&root, &version.name).join(MODEL_FILE);
        let was_production = model.production.as_deref() == Some(id);
        if stage == "production" {
            if let Some(previous) = model.production.clone().filter(|p| p != id) {
                // The one that was there is archived (its own record says so too, should the pointer be lost).
                if let Some((mut old, _)) = all_versions(&root)
                    .into_iter()
                    .find(|(v, _)| v.id == previous)
                {
                    old.stage = "archived".into();
                    files::write_json(
                        &version_dir(&root, &old.name, old.number).join(VERSION_FILE),
                        &old,
                    )?;
                }
            }
            version.stage = "none".into();
            model.production = Some(id.to_string());
            model.version = 1;
            files::write_json(&model_path, &model)?;
        } else {
            version.stage = stage.to_string();
            if was_production {
                model.production = None;
                model.version = 1;
                files::write_json(&model_path, &model)?;
            }
        }
        files::write_json(
            &version_dir(&root, &version.name, version.number).join(VERSION_FILE),
            &version,
        )?;
        Ok(assemble(&project_id, version, &model))
    }

    pub async fn update(&self, id: &str, tags: &[String], notes: &str) -> Result<ModelVersion> {
        check_tags(tags)?;
        check_notes(notes)?;
        let (project_id, root, mut version, model) = self.locate(id).await?;
        let _guard = self.files.guard().await;
        version.tags = tags.to_vec();
        version.notes = notes.to_string();
        files::write_json(
            &version_dir(&root, &version.name, version.number).join(VERSION_FILE),
            &version,
        )?;
        Ok(assemble(&project_id, version, &model))
    }

    /// A version in production is not deleted: promote another one (or archive it) first. Only the record goes; the
    /// caller removes the version's folder.
    pub async fn delete(&self, id: &str) -> Result<ModelVersion> {
        let (project_id, root, version, model) = self.locate(id).await?;
        if model.production.as_deref() == Some(id) {
            return Err(AppError::invalid(
                "This version is in production. Move another version to production, or archive this one, first.",
            ));
        }
        let _guard = self.files.guard().await;
        let _ = std::fs::remove_file(
            version_dir(&root, &version.name, version.number).join(VERSION_FILE),
        );
        Ok(assemble(&project_id, version, &model))
    }
}
