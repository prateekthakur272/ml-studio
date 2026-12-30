//! What a person prefers for a project, kept in the project's own `projectspec.json` (`description`, `python.version`,
//! `preferences:`), so it is read, reviewed and shared with the project. None of it is a request for anything, so changing it
//! never needs approval, and the file's `sandbox` and `python.interpreter` (which are requests) are left as they are.

use std::path::PathBuf;

use projectfile::{Manifest, Preferences, PythonSection};
use serde::{Deserialize, Serialize};
use studio_core::AppError;
use ts_rs::TS;

use crate::App;

type Reply<T> = Result<T, AppError>;

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ProjectPreferences {
    pub description: String,
    /// The Python the project's environment is made with, like `3.12`; none means the app's own default.
    #[ts(optional)]
    pub python_version: Option<String>,
    pub default_format: String,
    pub show_warnings: bool,
    pub auto_fit_on_open: bool,
    pub copy_external_data: bool,
}

impl Default for ProjectPreferences {
    fn default() -> Self {
        Self {
            description: String::new(),
            python_version: None,
            default_format: "onnx".into(),
            show_warnings: true,
            auto_fit_on_open: true,
            copy_external_data: false,
        }
    }
}

pub(crate) fn read_from(manifest: Option<&Manifest>) -> ProjectPreferences {
    let defaults = ProjectPreferences::default();
    let Some(m) = manifest else {
        return defaults;
    };
    let prefs = m.preferences.clone().unwrap_or_default();
    ProjectPreferences {
        description: m.description.clone().unwrap_or_default(),
        python_version: m.python.as_ref().and_then(|p| p.version.clone()),
        default_format: prefs.default_format.unwrap_or(defaults.default_format),
        show_warnings: prefs.show_warnings.unwrap_or(defaults.show_warnings),
        auto_fit_on_open: prefs.auto_fit_on_open.unwrap_or(defaults.auto_fit_on_open),
        copy_external_data: prefs
            .copy_external_data
            .unwrap_or(defaults.copy_external_data),
    }
}

pub fn write_to(
    root: &std::path::Path,
    name: &str,
    prefs: &ProjectPreferences,
) -> Reply<ProjectPreferences> {
    // A project opened from a plain folder has no file yet: it gets one, named as the app names it.
    if projectfile::load(root)
        .map_err(|e| AppError::invalid(e.message))?
        .is_none()
    {
        projectfile::create(root, &Manifest::new(name))
            .map_err(|e| AppError::invalid(e.to_string()))?;
    }
    let saved = projectfile::update(root, |m| {
        m.description = Some(prefs.description.trim().to_string()).filter(|d| !d.is_empty());
        let interpreter = m.python.as_ref().and_then(|p| p.interpreter.clone());
        m.python =
            (prefs.python_version.is_some() || interpreter.is_some()).then(|| PythonSection {
                interpreter,
                version: prefs.python_version.clone(),
            });
        m.preferences = Some(Preferences {
            default_format: Some(prefs.default_format.clone()),
            show_warnings: Some(prefs.show_warnings),
            auto_fit_on_open: Some(prefs.auto_fit_on_open),
            copy_external_data: Some(prefs.copy_external_data),
        });
    })
    .map_err(|e| AppError::invalid(e.message))?;
    Ok(read_from(Some(&saved)))
}

async fn root_and_name(app: &App, project_id: &str) -> Reply<(PathBuf, String)> {
    let project = app.state().core.projects.get(project_id).await?;
    Ok((PathBuf::from(project.root_path), project.name))
}

/// The project's preferences (the defaults for what its file does not say).
pub async fn project_preferences(app: &App, project_id: String) -> Reply<ProjectPreferences> {
    let (root, _) = root_and_name(app, &project_id).await?;
    let manifest = projectfile::load(&root).map_err(|e| AppError::invalid(e.message))?;
    Ok(read_from(manifest.as_ref()))
}

/// Writes the preferences into the project's file (all of them at once) and returns what is now there.
pub async fn project_preferences_set(
    app: &App,
    project_id: String,
    preferences: ProjectPreferences,
) -> Reply<ProjectPreferences> {
    let (root, name) = root_and_name(app, &project_id).await?;
    write_to(&root, &name, &preferences)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preferences_are_read_from_the_file_and_default_when_it_says_nothing() {
        assert_eq!(read_from(None), ProjectPreferences::default());
        let m = projectfile::parse(
            "{\"version\": 1, \"name\": \"x\", \"description\": \"d\", \"python\": {\"version\": \"3.11\"}, \"preferences\": {\"show_warnings\": false}}",
        )
        .unwrap();
        let p = read_from(Some(&m));
        assert_eq!(p.description, "d");
        assert_eq!(p.python_version.as_deref(), Some("3.11"));
        assert!(!p.show_warnings && p.auto_fit_on_open && p.default_format == "onnx");
    }

    #[test]
    fn saving_writes_the_project_file_and_keeps_what_the_project_asks_for() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        std::fs::write(
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"Faces\", \"python\": {\"interpreter\": \".venv/bin/python\"}, \"sandbox\": {\"network\": true}}",
        )
        .unwrap();
        let before = projectfile::load(root).unwrap().unwrap().grants();
        let chosen = ProjectPreferences {
            description: "  Finds faces ".into(),
            python_version: Some("3.11".into()),
            default_format: "safetensors".into(),
            show_warnings: false,
            auto_fit_on_open: false,
            copy_external_data: true,
        };
        let back = write_to(root, "Faces", &chosen).unwrap();
        assert_eq!(back.description, "Finds faces");
        let text = std::fs::read_to_string(root.join("projectspec.json")).unwrap();
        assert!(
            text.contains("\"default_format\": \"safetensors\"")
                && text.contains("\"version\": \"3.11\""),
            "{text}"
        );
        assert_eq!(projectfile::load(root).unwrap().unwrap().grants(), before);
        // A value the file cannot hold is refused and nothing changes.
        let mut bad = chosen.clone();
        bad.python_version = Some("2.7".into());
        assert!(write_to(root, "Faces", &bad).is_err());
        assert_eq!(
            std::fs::read_to_string(root.join("projectspec.json")).unwrap(),
            text
        );
        // A folder with no project file gets one.
        let plain = tempfile::tempdir().unwrap();
        write_to(plain.path(), "Plain", &ProjectPreferences::default()).unwrap();
        assert_eq!(
            projectfile::load(plain.path()).unwrap().unwrap().name,
            "Plain"
        );
    }
}
