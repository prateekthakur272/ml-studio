//! Ruff (lint and format) run on the project's own Python, on text the editor sends (so unsaved edits are
//! checked too). A short-lived process per call: nothing is kept running.

use std::path::Path;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use supervisor::{ProcessType, SpawnRequest, Supervisor};
use ts_rs::TS;

use crate::error::{Result, RuntimeError};
use crate::exec::capture_with_input;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum Severity {
    Error,
    Warning,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Diagnostic {
    /// Ruff's rule, e.g. "F401"; empty for a syntax error.
    pub code: String,
    pub message: String,
    /// 1-based.
    pub line: u32,
    pub column: u32,
    pub end_line: u32,
    pub end_column: u32,
    pub severity: Severity,
    pub fixable: bool,
}

#[derive(Deserialize)]
struct Position {
    row: u32,
    column: u32,
}

#[derive(Deserialize)]
struct Raw {
    code: Option<String>,
    message: String,
    location: Position,
    end_location: Position,
    #[serde(default)]
    fix: Option<serde_json::Value>,
}

/// Ruff's `--output-format json`. A rule's findings are warnings; code that does not even parse is an error.
pub fn parse_diagnostics(json: &str) -> Result<Vec<Diagnostic>> {
    let raw: Vec<Raw> = serde_json::from_str(json.trim().if_empty("[]"))
        .map_err(|e| RuntimeError::Failed(format!("Ruff's answer was not readable: {e}")))?;
    Ok(raw
        .into_iter()
        .map(|r| {
            // Code that does not parse: older Ruff gives no rule, newer gives "invalid-syntax".
            let syntax = r.code.as_deref().is_none_or(|c| c == "invalid-syntax");
            Diagnostic {
                severity: if syntax {
                    Severity::Error
                } else {
                    Severity::Warning
                },
                code: if syntax {
                    String::new()
                } else {
                    r.code.unwrap_or_default()
                },
                message: r.message,
                line: r.location.row,
                column: r.location.column,
                end_line: r.end_location.row,
                end_column: r.end_location.column,
                fixable: r.fix.is_some_and(|f| !f.is_null()),
            }
        })
        .collect())
}

trait IfEmpty {
    fn if_empty<'a>(&'a self, fallback: &'a str) -> &'a str;
}
impl IfEmpty for str {
    fn if_empty<'a>(&'a self, fallback: &'a str) -> &'a str {
        if self.is_empty() {
            fallback
        } else {
            self
        }
    }
}

fn request(python: &Path, project: &Path, args: &[&str]) -> SpawnRequest {
    let mut all = vec!["-I", "-m", "ruff"];
    all.extend_from_slice(args);
    SpawnRequest::new(ProcessType::Python, python.display().to_string())
        .args(all)
        .cwd(project)
        .timeout(Duration::from_secs(20))
}

fn missing(out: &crate::exec::Captured) -> bool {
    out.stderr.contains("No module named ruff") || out.stderr.contains("No module named 'ruff'")
}

const NOT_INSTALLED: &str = "Ruff is not installed in this project's Python. Reinstall the environment in Packages to add it.";

/// Problems in `source`, as if it were the file `filename` (relative to the project: its settings apply).
pub async fn lint(
    supervisor: &Supervisor,
    python: &Path,
    project: &Path,
    filename: &str,
    source: &str,
) -> Result<Vec<Diagnostic>> {
    check_filename(filename)?;
    let req = request(
        python,
        project,
        &[
            "check",
            "--output-format",
            "json",
            "--no-cache",
            "--exit-zero",
            "--stdin-filename",
            filename,
            "-",
        ],
    );
    let out = capture_with_input(supervisor, req, source.as_bytes()).await?;
    if missing(&out) {
        return Err(RuntimeError::ToolMissing(NOT_INSTALLED.into()));
    }
    if !out.success() {
        return Err(RuntimeError::Failed(format!(
            "Ruff could not check this file: {}",
            out.reason()
        )));
    }
    parse_diagnostics(&out.stdout)
}

/// The formatted text. Code that does not parse is not changed: Ruff's message is returned instead.
pub async fn format(
    supervisor: &Supervisor,
    python: &Path,
    project: &Path,
    filename: &str,
    source: &str,
) -> Result<String> {
    check_filename(filename)?;
    let req = request(
        python,
        project,
        &["format", "--no-cache", "--stdin-filename", filename, "-"],
    );
    let out = capture_with_input(supervisor, req, source.as_bytes()).await?;
    if missing(&out) {
        return Err(RuntimeError::ToolMissing(NOT_INSTALLED.into()));
    }
    if !out.success() {
        return Err(RuntimeError::Failed(format!(
            "This file cannot be formatted: {}",
            out.reason()
        )));
    }
    Ok(out.stdout)
}

/// The name is only a label for Ruff's settings and messages, but it must not be an option.
fn check_filename(name: &str) -> Result<()> {
    if name.is_empty()
        || name.starts_with('-')
        || name.contains('\0')
        || name.starts_with('/')
        || name.split('/').any(|p| p == "..")
    {
        return Err(RuntimeError::Invalid(
            "That is not a file inside the project.".into(),
        ));
    }
    Ok(())
}
