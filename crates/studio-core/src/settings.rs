//! Application settings: one JSON value per key, typed on the Rust side.

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::files;
use crate::project_files::ProjectFiles;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq, Default)]
#[serde(rename_all = "lowercase")]
#[ts(export)]
pub enum Theme {
    #[default]
    System,
    Light,
    Dark,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[ts(export)]
#[serde(rename_all = "camelCase", default)]
pub struct AppSettings {
    pub theme: Theme,
    pub editor_font_size: u8,
    pub terminal_font_size: u8,
    pub restore_windows: bool,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            theme: Theme::System,
            editor_font_size: 14,
            terminal_font_size: 13,
            restore_windows: true,
        }
    }
}

impl AppSettings {
    fn validate(&self) -> Result<()> {
        if !(8..=32).contains(&self.editor_font_size)
            || !(8..=32).contains(&self.terminal_font_size)
        {
            return Err(AppError::invalid("Font sizes are between 8 and 32."));
        }
        Ok(())
    }
}

const FILE: &str = "settings.json";

#[derive(Clone)]
pub struct Settings {
    files: ProjectFiles,
}

impl Settings {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    pub async fn get(&self) -> Result<AppSettings> {
        match files::read_json::<AppSettings>(&self.files.app_dir().join(FILE)) {
            Ok(found) => Ok(found.unwrap_or_default()),
            // Unknown or missing fields fall back to defaults (serde `default`), and a file that cannot be read does not
            // stop the app: it is replaced on the next save.
            Err(error) => {
                tracing::warn!(%error, "the settings file could not be read, so the defaults are used");
                Ok(AppSettings::default())
            }
        }
    }

    pub async fn set(&self, settings: &AppSettings) -> Result<AppSettings> {
        settings.validate()?;
        let _guard = self.files.guard().await;
        files::write_json(&self.files.app_dir().join(FILE), settings)?;
        Ok(settings.clone())
    }
}
