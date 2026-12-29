//! Application settings: one JSON value per key, typed on the Rust side.

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::storage::Db;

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

const KEY: &str = "app";

#[derive(Clone)]
pub struct Settings {
    db: Db,
}

impl Settings {
    pub fn new(db: Db) -> Self {
        Self { db }
    }

    pub async fn get(&self) -> Result<AppSettings> {
        let found: Option<(String,)> =
            sqlx::query_as("SELECT value_json FROM settings WHERE key = ?")
                .bind(KEY)
                .fetch_optional(&self.db.pool)
                .await?;
        match found {
            // Unknown or missing fields fall back to defaults, so an older or
            // newer settings blob never stops the app.
            Some((text,)) => Ok(serde_json::from_str(&text).unwrap_or_default()),
            None => Ok(AppSettings::default()),
        }
    }

    pub async fn set(&self, settings: &AppSettings) -> Result<AppSettings> {
        settings.validate()?;
        sqlx::query(
            "INSERT INTO settings (key, value_json) VALUES (?, ?) \
             ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json",
        )
        .bind(KEY)
        .bind(serde_json::to_string(settings)?)
        .execute(&self.db.pool)
        .await?;
        Ok(settings.clone())
    }
}
