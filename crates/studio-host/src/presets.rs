//! Saved settings for runs, as files that go with the project: `<project>/workflows/presets/<kind>/<name>.json`, where the kind is
//! `train`, `evaluate` or `convert`. A preset is only settings: loading one fills the form of a run, and the run is checked
//! and started like any other (what it reads must be mounted or allowed).

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use studio_core::{AppError, ErrorCode, Problem};
use ts_rs::TS;

use crate::App;

type Reply<T> = Result<T, AppError>;

pub const KINDS: [&str; 3] = ["train", "evaluate", "convert"];
const MAX_BYTES: usize = 64 * 1024;

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ConfigPreset {
    pub kind: String,
    pub name: String,
    pub description: String,
    #[ts(type = "Record<string, unknown>")]
    pub config: Value,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ConfigListing {
    pub presets: Vec<ConfigPreset>,
    /// Files that could not be used, and why: listed, not hidden.
    pub problems: Vec<Problem>,
}

/// What is in the file.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct File {
    version: u32,
    #[serde(default)]
    description: String,
    config: Value,
}

fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.chars().count() <= 60
        && name == name.trim()
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '-' | '_'))
}

fn check_kind(kind: &str) -> Reply<()> {
    if KINDS.contains(&kind) {
        Ok(())
    } else {
        Err(AppError::invalid(
            "A preset is for train, evaluate or convert.",
        ))
    }
}

fn folder(root: &Path, kind: &str) -> PathBuf {
    root.join("workflows").join("presets").join(kind)
}

fn file_of(root: &Path, kind: &str, name: &str) -> Reply<PathBuf> {
    check_kind(kind)?;
    if !valid_name(name) {
        return Err(AppError::invalid(
            "A preset name is 1 to 60 letters, digits, spaces, - or _.",
        ));
    }
    Ok(folder(root, kind).join(format!("{name}.json")))
}

pub(crate) fn list_in(root: &Path, kind: Option<&str>) -> ConfigListing {
    let mut listing = ConfigListing {
        presets: vec![],
        problems: vec![],
    };
    for k in KINDS.iter().filter(|k| kind.is_none_or(|want| want == **k)) {
        let Ok(entries) = std::fs::read_dir(folder(root, k)) else {
            continue;
        };
        let mut paths: Vec<PathBuf> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.extension().is_some_and(|x| x == "json"))
            .collect();
        paths.sort();
        for path in paths {
            let name = path
                .file_stem()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            let problem = |message: String| Problem {
                path: path.to_string_lossy().to_string(),
                message,
            };
            if !valid_name(&name) {
                listing.problems.push(problem(
                    "The file name is not a preset name (letters, digits, spaces, - or _).".into(),
                ));
                continue;
            }
            match studio_core::files::read_json::<File>(&path) {
                Ok(Some(file)) if file.config.is_object() => listing.presets.push(ConfigPreset {
                    kind: k.to_string(),
                    name,
                    description: file.description,
                    config: file.config,
                }),
                Ok(Some(_)) => listing
                    .problems
                    .push(problem("`config` must be a mapping of settings.".into())),
                Ok(None) => {}
                Err(error) => listing
                    .problems
                    .push(problem(error.details.unwrap_or(error.message))),
            }
        }
    }
    listing
}

pub fn save_in(
    root: &Path,
    kind: &str,
    name: &str,
    description: &str,
    config: &Value,
) -> Reply<ConfigPreset> {
    let path = file_of(root, kind, name)?;
    if !config.is_object() {
        return Err(AppError::invalid("A preset is a mapping of settings."));
    }
    if description.len() > 500 || description.contains('\n') {
        return Err(AppError::invalid(
            "A description is one line of at most 500 characters.",
        ));
    }
    if config.to_string().len() > MAX_BYTES {
        return Err(AppError::invalid("That preset is too large."));
    }
    studio_core::files::write_json(
        &path,
        &File {
            version: 1,
            description: description.to_string(),
            config: config.clone(),
        },
    )?;
    Ok(ConfigPreset {
        kind: kind.to_string(),
        name: name.to_string(),
        description: description.to_string(),
        config: config.clone(),
    })
}

pub(crate) fn delete_in(root: &Path, kind: &str, name: &str) -> Reply<()> {
    let path = file_of(root, kind, name)?;
    match std::fs::remove_file(&path) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            Err(AppError::not_found("That preset does not exist."))
        }
        Err(e) => {
            Err(AppError::new(ErrorCode::Io, "The preset could not be removed.").with_details(e))
        }
    }
}

async fn root_of(app: &App, project_id: &str) -> Reply<PathBuf> {
    let project = app.state().core.projects.get(project_id).await?;
    Ok(PathBuf::from(project.root_path))
}

/// The presets of the project (of one kind, or all), and the files that could not be used.
pub async fn config_list(
    app: &App,
    project_id: String,
    kind: Option<String>,
) -> Reply<ConfigListing> {
    if let Some(kind) = &kind {
        check_kind(kind)?;
    }
    let root = root_of(app, &project_id).await?;
    Ok(list_in(&root, kind.as_deref()))
}

pub async fn config_save(
    app: &App,
    project_id: String,
    kind: String,
    name: String,
    description: String,
    config: Value,
) -> Reply<ConfigPreset> {
    let root = root_of(app, &project_id).await?;
    save_in(&root, &kind, &name, &description, &config)
}

pub async fn config_delete(app: &App, project_id: String, kind: String, name: String) -> Reply<()> {
    let root = root_of(app, &project_id).await?;
    delete_in(&root, &kind, &name)
}

/// The files of the project that cannot be used (records, approvals, presets), and why. Nothing is changed.
pub async fn project_check(app: &App, project_id: String) -> Reply<Vec<Problem>> {
    let root = root_of(app, &project_id).await?;
    let mut problems = app.state().core.check_project(&project_id).await?;
    problems.extend(list_in(&root, None).problems);
    Ok(problems)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_preset_is_a_file_that_comes_back_and_can_be_removed() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let saved = save_in(
            root,
            "train",
            "fast baseline",
            "small and quick",
            &json!({"epochs": 3, "lr": 0.001}),
        )
        .unwrap();
        assert!(root
            .join("workflows/presets/train/fast baseline.json")
            .is_file());
        let text = std::fs::read_to_string(root.join("workflows/presets/train/fast baseline.json"))
            .unwrap();
        assert!(
            text.contains("\"version\": 1") && text.contains("\"epochs\": 3"),
            "{text}"
        );
        let listing = list_in(root, None);
        assert_eq!(listing.presets, vec![saved]);
        assert!(list_in(root, Some("evaluate")).presets.is_empty());
        delete_in(root, "train", "fast baseline").unwrap();
        assert!(list_in(root, None).presets.is_empty());
        assert_eq!(
            delete_in(root, "train", "fast baseline").unwrap_err().code,
            ErrorCode::NotFound
        );
    }

    #[test]
    fn names_kinds_and_settings_are_checked_and_a_hand_made_mistake_is_listed() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for bad in ["", " x", "../x", "a/b", "x.y"] {
            assert!(
                save_in(root, "train", bad, "", &json!({})).is_err(),
                "{bad:?}"
            );
        }
        assert!(save_in(root, "deploy", "x", "", &json!({})).is_err());
        assert!(save_in(root, "train", "x", "", &json!([1])).is_err());
        assert!(save_in(root, "train", "x", "two\nlines", &json!({})).is_err());
        // A file written by hand with a mistake is shown with its path, and does not hide the good ones.
        save_in(root, "train", "good", "", &json!({"epochs": 1})).unwrap();
        std::fs::write(
            root.join("workflows/presets/train/typo.json"),
            "{\"version\": 1, \"confg\": {}}",
        )
        .unwrap();
        std::fs::write(
            root.join("workflows/presets/train/list.json"),
            "{\"version\": 1, \"config\": [1]}",
        )
        .unwrap();
        let listing = list_in(root, Some("train"));
        assert_eq!(listing.presets.len(), 1);
        assert_eq!(listing.problems.len(), 2);
        assert!(listing
            .problems
            .iter()
            .any(|p| p.path.ends_with("typo.json")));
    }
}
