//! What a Python interpreter is. Never trusted from its name: it is run once,
//! in isolated mode, and asked.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

use serde::{Deserialize, Serialize};
use supervisor::{ProcessType, SpawnRequest, Supervisor};
use ts_rs::TS;

use crate::error::{Result, RuntimeError};
use crate::exec::capture;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq, Hash)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum InterpreterKind {
    /// The project's own uv environment (`<project>/.venv`).
    Uv,
    /// A virtual environment in the project (`.venv`, `venv`).
    Venv,
    Conda,
    /// Found on the machine (PATH, a package manager's, uv's managed Pythons).
    System,
    /// Chosen by the user by path.
    Custom,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Interpreter {
    pub path: String,
    pub kind: InterpreterKind,
    pub version: String,
    pub implementation: String,
    pub prefix: String,
    pub base_prefix: String,
    pub platform: String,
    /// Inside a virtual environment (its prefix differs from its base).
    pub is_venv: bool,
    /// A short label for lists: "Python 3.12.13 (.venv)".
    pub label: String,
}

impl Interpreter {
    pub fn version_tuple(&self) -> (u32, u32, u32) {
        let mut parts = self
            .version
            .split(|c: char| !c.is_ascii_digit())
            .filter_map(|p| p.parse().ok());
        (
            parts.next().unwrap_or(0),
            parts.next().unwrap_or(0),
            parts.next().unwrap_or(0),
        )
    }
}

#[derive(Deserialize)]
struct Reported {
    version: String,
    implementation: String,
    prefix: String,
    base_prefix: String,
    platform: String,
}

const PROBE: &str = "import json, platform, sys, sysconfig; \
print(json.dumps({'version': platform.python_version(), 'implementation': platform.python_implementation(), \
'prefix': sys.prefix, 'base_prefix': sys.base_prefix, 'platform': sysconfig.get_platform()}))";

type CacheKey = (PathBuf, Option<SystemTime>);

/// Probing starts a process, so what was learned is kept until the file changes.
#[derive(Default)]
pub struct ProbeCache(Mutex<BTreeMap<CacheKey, Interpreter>>);

fn modified(path: &Path) -> Option<SystemTime> {
    std::fs::metadata(path).and_then(|m| m.modified()).ok()
}

/// Runs the interpreter once (`-I`: no user site, no environment, no cwd on the path).
pub async fn probe(
    supervisor: &Supervisor,
    cache: &ProbeCache,
    path: &Path,
    kind: InterpreterKind,
    label_hint: Option<&str>,
) -> Result<Interpreter> {
    if !path.is_absolute() {
        return Err(RuntimeError::Invalid(
            "an interpreter is given by its full path".into(),
        ));
    }
    if !path.is_file() {
        return Err(RuntimeError::NotFound(format!(
            "{} does not exist",
            path.display()
        )));
    }
    let key = (path.to_path_buf(), modified(path));
    if let Some(found) = cache.0.lock().unwrap().get(&key) {
        let mut found = found.clone();
        found.kind = kind;
        return Ok(found);
    }
    let request = SpawnRequest::new(supervisor::ProcessType::Python, path.display().to_string())
        .args(["-I", "-c", PROBE])
        .timeout(Duration::from_secs(15));
    let _ = ProcessType::Python;
    let out = capture(supervisor, request).await?;
    if !out.success() {
        return Err(RuntimeError::Probe(format!(
            "{}: {}",
            path.display(),
            out.reason()
        )));
    }
    let reported: Reported = serde_json::from_str(out.stdout.trim()).map_err(|e| {
        RuntimeError::Probe(format!("{} gave an unexpected answer: {e}", path.display()))
    })?;
    let interpreter = Interpreter {
        path: path.display().to_string(),
        kind,
        label: match label_hint {
            Some(hint) => format!("Python {} ({hint})", reported.version),
            None => format!("Python {}", reported.version),
        },
        is_venv: reported.prefix != reported.base_prefix,
        version: reported.version,
        implementation: reported.implementation,
        prefix: reported.prefix,
        base_prefix: reported.base_prefix,
        platform: reported.platform,
    };
    cache.0.lock().unwrap().insert(key, interpreter.clone());
    Ok(interpreter)
}

/// The interpreter inside a virtual environment folder.
pub fn venv_python(venv: &Path) -> PathBuf {
    if cfg!(windows) {
        venv.join("Scripts").join("python.exe")
    } else {
        venv.join("bin").join("python")
    }
}
