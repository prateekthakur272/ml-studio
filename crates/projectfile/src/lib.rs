//! The project specification `projectspec.json`: the project's meta, preferences, mounts and artifacts, and what it asks
//! for. See `docs/project-file.md`.

pub mod mounts;

use std::collections::BTreeMap;
use std::fmt;
use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

pub const FILE: &str = "projectspec.json";
pub const VERSION: u32 = 1;

#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct PythonSection {
    /// The interpreter the project's services and runs use (relative to the project, or absolute).
    #[serde(default)]
    #[ts(optional)]
    pub interpreter: Option<String>,
    /// The Python the project's environment is made with, like `3.12` (used when the environment is made).
    #[serde(default)]
    #[ts(optional)]
    pub version: Option<String>,
}

/// What a person prefers for the project: how its screens and imports behave. Not a request for anything, so changing it is
/// never something to approve.
#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct Preferences {
    /// The model format offered first (`onnx`, `safetensors`, ...).
    #[serde(default)]
    #[ts(optional)]
    pub default_format: Option<String>,
    /// Show a model's warnings.
    #[serde(default)]
    #[ts(optional)]
    pub show_warnings: Option<bool>,
    /// Fit a model's graph to the window when it opens.
    #[serde(default)]
    #[ts(optional)]
    pub auto_fit_on_open: Option<bool>,
    /// Copy the external data files a model names into the project when importing it.
    #[serde(default)]
    #[ts(optional)]
    pub copy_external_data: Option<bool>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct SandboxSection {
    #[serde(default)]
    pub network: bool,
    #[serde(default)]
    pub readable: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct Manifest {
    pub version: u32,
    pub name: String,
    /// What the project is, in a line.
    #[serde(default)]
    #[ts(optional)]
    pub description: Option<String>,
    #[serde(default)]
    #[ts(optional)]
    pub python: Option<PythonSection>,
    #[serde(default)]
    pub sandbox: Option<SandboxSection>,
    #[serde(default)]
    #[ts(optional)]
    pub preferences: Option<Preferences>,
    /// Datasets and sample folders, mounted by path (see `mounts`).
    #[serde(default)]
    #[ts(optional)]
    pub mounts: Option<mounts::MountsSection>,
    /// The model and weight files of the project: paths inside it, relative to it.
    #[serde(default)]
    #[ts(optional)]
    pub artifacts: Option<ArtifactsSection>,
}

/// The files in `artifacts/` that are the project's: its models and its weights.
#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct ArtifactsSection {
    #[serde(default)]
    pub models: Vec<String>,
    #[serde(default)]
    pub weights: Vec<String>,
}

impl ArtifactsSection {
    pub fn is_empty(&self) -> bool {
        self.models.is_empty() && self.weights.is_empty()
    }

    fn check(&self) -> Result<(), ParseError> {
        for (kind, list) in [("models", &self.models), ("weights", &self.weights)] {
            let mut seen = std::collections::BTreeSet::new();
            for path in list {
                if path.trim().is_empty()
                    || path.contains('\0')
                    || Path::new(path).is_absolute()
                    || path.starts_with('/')
                    || path.starts_with('\\')
                    || path.chars().nth(1) == Some(':')
                    || leaves_the_project(path)
                {
                    return Err(ParseError::plain(format!(
                        "`artifacts.{kind}` lists files inside the project, as paths relative to it: \"{path}\" is not."
                    )));
                }
                if !seen.insert(path.trim_start_matches("./").to_string()) {
                    return Err(ParseError::plain(format!(
                        "`artifacts.{kind}` lists \"{path}\" twice."
                    )));
                }
            }
        }
        Ok(())
    }
}

/// What a manifest asks the app to allow: running a program as the project's Python, network access for
/// notebooks, and extra folders notebooks may read. Everything else in a manifest is harmless data. Paths are
/// kept as written, so moving the project folder does not change what was approved.
#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Grants {
    pub interpreter: Option<String>,
    pub network: bool,
    /// Sorted, so the order in the file does not matter.
    pub readable: Vec<String>,
    /// Datasets the project's `mounts.datasets` names that are **outside the project** (a full path, or one that
    /// climbs out with `..`), as written. Naming one does nothing by itself, but approving lets the project read it.
    pub datasets: Vec<String>,
    /// The same for `mounts.dir`.
    pub directories: Vec<String>,
}

impl Grants {
    pub fn is_empty(&self) -> bool {
        self.interpreter.is_none()
            && !self.network
            && self.readable.is_empty()
            && self.datasets.is_empty()
            && self.directories.is_empty()
    }

    /// A hash of exactly these grants. Approving one fingerprint approves nothing else: a file that asks for
    /// more, or for something different, has another one.
    pub fn fingerprint(&self) -> String {
        use sha2::{Digest, Sha256};
        let canonical = serde_json::json!({
            "interpreter": self.interpreter,
            "network": self.network,
            "readable": self.readable,
            "datasets": self.datasets,
            "directories": self.directories,
        });
        Sha256::digest(canonical.to_string().as_bytes())
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect()
    }
}

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ParseError {
    pub message: String,
    #[ts(type = "number | null")]
    pub line: Option<usize>,
    #[ts(type = "number | null")]
    pub column: Option<usize>,
}

impl fmt::Display for ParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match (self.line, self.column) {
            (Some(l), Some(c)) => write!(f, "line {l}, column {c}: {}", self.message),
            _ => f.write_str(&self.message),
        }
    }
}

impl ParseError {
    pub fn plain(message: impl Into<String>) -> Self {
        Self {
            message: message.into(),
            line: None,
            column: None,
        }
    }

    pub fn from_json(e: &serde_json::Error) -> Self {
        // The library's text repeats the position; the position is kept apart.
        let message = e.to_string();
        let message = message
            .split(" at line ")
            .next()
            .unwrap_or(&message)
            .to_string();
        let message = message.replace(
            "data did not match any variant of untagged enum MountEntry",
            "each mount is a path, or an object with a `name` and a `path`",
        );
        let known = e.line() > 0;
        Self {
            message,
            line: known.then(|| e.line()),
            column: known.then(|| e.column()),
        }
    }
}

fn name_ok(name: &str) -> bool {
    !name.trim().is_empty() && name.len() <= 120 && !name.contains('\n')
}

fn path_ok(p: &str) -> bool {
    !p.trim().is_empty() && !p.contains('\0')
}

impl Manifest {
    pub fn new(name: &str) -> Self {
        Self {
            version: VERSION,
            name: name.to_string(),
            description: None,
            python: None,
            sandbox: None,
            preferences: None,
            mounts: None,
            artifacts: None,
        }
    }

    fn check(&self) -> Result<(), ParseError> {
        if self.version != VERSION {
            return Err(ParseError::plain(format!(
                "`version` is {}, but this app reads version {VERSION}.",
                self.version
            )));
        }
        if !name_ok(&self.name) {
            return Err(ParseError::plain(
                "`name` is 1 to 120 characters on one line.",
            ));
        }
        mounts::Mounts::of(self.mounts.as_ref())?;
        if let Some(artifacts) = &self.artifacts {
            artifacts.check()?;
        }
        if let Some(d) = &self.description {
            if d.chars().count() > 500 || d.contains('\n') {
                return Err(ParseError::plain(
                    "`description` is one line of at most 500 characters.",
                ));
            }
        }
        if let Some(v) = self.python.as_ref().and_then(|p| p.version.as_deref()) {
            let ok = v.strip_prefix("3.").is_some_and(|m| {
                !m.is_empty() && m.len() <= 2 && m.chars().all(|c| c.is_ascii_digit())
            });
            if !ok {
                return Err(ParseError::plain(
                    "`python.version` is a Python 3 version like \"3.12\".",
                ));
            }
        }
        if let Some(f) = self
            .preferences
            .as_ref()
            .and_then(|p| p.default_format.as_deref())
        {
            if f.is_empty()
                || f.len() > 20
                || !f.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
            {
                return Err(ParseError::plain(
                    "`preferences.default_format` is a format name like `onnx`.",
                ));
            }
        }
        if let Some(i) = self.python.as_ref().and_then(|p| p.interpreter.as_deref()) {
            if !path_ok(i) {
                return Err(ParseError::plain("`python.interpreter` is a path."));
            }
        }
        if let Some(s) = &self.sandbox {
            if !s.readable.iter().all(|p| path_ok(p)) {
                return Err(ParseError::plain("`sandbox.readable` lists paths."));
            }
        }
        Ok(())
    }

    /// What this manifest asks the app to allow.
    pub fn grants(&self) -> Grants {
        let mut readable = self
            .sandbox
            .as_ref()
            .map(|s| s.readable.clone())
            .unwrap_or_default();
        readable.sort();
        readable.dedup();
        Grants {
            interpreter: self.python.as_ref().and_then(|p| p.interpreter.clone()),
            network: self.sandbox.as_ref().is_some_and(|s| s.network),
            readable,
            datasets: vec![],
            directories: vec![],
        }
    }

    /// The interpreter the manifest pins, as a full path.
    pub fn interpreter(&self, root: &Path) -> Option<PathBuf> {
        self.python
            .as_ref()?
            .interpreter
            .as_deref()
            .map(|p| resolve(root, p))
    }
}

/// A full path as written: a drive path, or one from a root (`/mnt/x`), which on Windows
/// `Path::is_absolute` would not call full because it has no drive.
fn is_full(path: &str) -> bool {
    Path::new(path).is_absolute() || path.starts_with('/') || path.starts_with('\\')
}

/// Whether a path as written points outside the project: a full path, or one that climbs out with `..`.
pub fn leaves_the_project(path: &str) -> bool {
    is_full(path)
        || Path::new(path)
            .components()
            .any(|c| matches!(c, Component::ParentDir))
}

/// What the project asks the app to allow: what its specification asks, and the places outside the project that its
/// mounts name.
pub fn grants_of(manifest: Option<&Manifest>, mounts: &mounts::Mounts) -> Grants {
    let mut grants = manifest.map(Manifest::grants).unwrap_or(Grants {
        interpreter: None,
        network: false,
        readable: vec![],
        datasets: vec![],
        directories: vec![],
    });
    grants.datasets = mounts::Mounts::outside(&mounts.datasets);
    grants.directories = mounts::Mounts::outside(&mounts.directories);
    grants
}

pub fn parse(text: &str) -> Result<Manifest, ParseError> {
    let manifest: Manifest = serde_json::from_str(text).map_err(|e| ParseError::from_json(&e))?;
    manifest.check()?;
    Ok(manifest)
}

/// The file's text: pretty, in a fixed order, with what is empty or unset left out (it reads back as the same thing).
pub fn to_json(manifest: &Manifest) -> String {
    fn strip(value: Value) -> Option<Value> {
        match value {
            Value::Null => None,
            Value::Array(items) if items.is_empty() => None,
            Value::Array(items) => Some(Value::Array(items.into_iter().filter_map(Some).collect())),
            Value::Object(map) => {
                let kept: serde_json::Map<String, Value> = map
                    .into_iter()
                    .filter_map(|(k, v)| strip(v).map(|v| (k, v)))
                    .collect();
                (!kept.is_empty()).then_some(Value::Object(kept))
            }
            other => Some(other),
        }
    }
    let value = serde_json::to_value(manifest).unwrap_or(Value::Null);
    let mut text =
        serde_json::to_string_pretty(&strip(value).unwrap_or(Value::Null)).unwrap_or_default();
    text.push('\n');
    text
}

/// `Ok(None)` when the project has no manifest; an error when it has one that cannot be used.
pub fn load(root: &Path) -> Result<Option<Manifest>, ParseError> {
    let text = match std::fs::read_to_string(root.join(FILE)) {
        Ok(t) => t,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(ParseError::plain(format!("{FILE} cannot be read: {e}"))),
    };
    parse(&text).map(Some)
}

/// Changes the manifest that is there (`change` gets it) and writes it whole-or-nothing. An error when there is none or it
/// cannot be used: it is never replaced by a guess. What `change` leaves must still be a valid manifest.
pub fn update(root: &Path, change: impl FnOnce(&mut Manifest)) -> Result<Manifest, ParseError> {
    let mut manifest =
        load(root)?.ok_or_else(|| ParseError::plain(format!("This folder has no {FILE}.")))?;
    change(&mut manifest);
    manifest.check()?;
    let io = |e: std::io::Error| ParseError::plain(format!("{FILE} cannot be written: {e}"));
    let target = root.join(FILE);
    let temp = root.join(format!(".{FILE}.part"));
    std::fs::write(&temp, to_json(&manifest)).map_err(io)?;
    std::fs::rename(&temp, &target).map_err(|e| {
        let _ = std::fs::remove_file(&temp);
        io(e)
    })?;
    Ok(manifest)
}

/// Writes a first manifest. **Never replaces** one that exists. Returns whether it wrote.
pub fn create(root: &Path, manifest: &Manifest) -> std::io::Result<bool> {
    let target = root.join(FILE);
    match std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&target)
    {
        Ok(mut file) => {
            use std::io::Write;
            file.write_all(to_json(manifest).as_bytes())?;
            Ok(true)
        }
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(false),
        Err(e) => Err(e),
    }
}

/// A path as a full path: full ones stay, others are relative to the project. `.` and `a/..` are folded away.
pub fn resolve(root: &Path, value: &str) -> PathBuf {
    let joined = if is_full(value) {
        PathBuf::from(value)
    } else {
        root.join(value)
    };
    let mut out = PathBuf::new();
    for part in joined.components() {
        match part {
            Component::CurDir => {}
            Component::ParentDir => {
                if !out.pop() {
                    out.push("..");
                }
            }
            other => out.push(other.as_os_str()),
        }
    }
    out
}

/// The settings of a workflow step with its dataset, weights and model turned into full paths. A dataset may be the
/// name of one of `datasets` (already full paths: what is mounted on this computer, and what the manifest declares).
/// Only the keys that are paths for that kind of step are touched (for a training, `model` is an architecture, not a
/// file); `{"from": ...}` references are left alone.
pub fn resolve_config(
    kind: &str,
    config: &Value,
    root: &Path,
    datasets: &BTreeMap<String, PathBuf>,
) -> Value {
    let keys: &[&str] = match kind {
        "train" => &["dataset", "weights"],
        "evaluate" => &["dataset", "model"],
        "convert" | "load" => &["source"],
        _ => &[],
    };
    let Value::Object(map) = config else {
        return config.clone();
    };
    let mut out = map.clone();
    for key in keys {
        if let Some(Value::String(text)) = map.get(*key) {
            let full = match (*key, datasets.get(text)) {
                ("dataset", Some(path)) => path.clone(),
                _ => resolve(root, text),
            };
            out.insert(
                (*key).to_string(),
                Value::String(full.display().to_string()),
            );
        }
    }
    Value::Object(out)
}

/// A folder name made from a project name: what a file system cannot hold becomes `-`, spaces and dots at the
/// ends go, and a name that is nothing but that is refused.
pub fn folder_name(name: &str) -> Result<String, ParseError> {
    let mapped: String = name
        .trim()
        .chars()
        .map(|c| {
            if c.is_control() || "/\\:*?\"<>|".contains(c) {
                '-'
            } else {
                c
            }
        })
        .collect();
    let trimmed = mapped.trim_matches(|c: char| c == '.' || c == ' ' || c == '-');
    if trimmed.is_empty() {
        return Err(ParseError::plain(
            "The project name has no letters or digits to make a folder name from.",
        ));
    }
    // Windows keeps these for devices.
    const RESERVED: [&str; 8] = ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "LPT1", "LPT2"];
    let mut out: String = trimmed.chars().take(100).collect();
    if RESERVED.contains(&out.to_uppercase().as_str()) {
        out.push('_');
    }
    Ok(out)
}

/// The folder `init` would use for `name` inside `location`.
pub fn project_path(location: &Path, name: &str) -> Result<PathBuf, ParseError> {
    if !location.is_absolute() {
        return Err(ParseError::plain("The location must be a full path."));
    }
    Ok(location.join(folder_name(name)?))
}

/// What a new project starts with besides its manifest.
const GITIGNORE: &str = "# The project's Python environment is made again from pyproject.toml and uv.lock\n.venv/\n__pycache__/\n.ipynb_checkpoints/\n";

/// Makes the project folder `<location>/<name>` and starts it: `projectspec.json`, `artifacts/`, `workflows/`, `notebooks/`, `.gitignore`.
/// The folder must not exist yet, or be empty: nothing in an existing folder is replaced or mixed with. If
/// something fails after the folder was made, what was made is removed again. Returns the project's folder.
pub fn init(location: &Path, name: &str) -> Result<PathBuf, ParseError> {
    let root = project_path(location, name)?;
    let existed = root.exists();
    if existed {
        let empty = std::fs::read_dir(&root)
            .map(|mut d| d.next().is_none())
            .unwrap_or(false);
        if !root.is_dir() || !empty {
            return Err(ParseError::plain(format!(
                "\"{}\" already exists and is not an empty folder. Choose another name or location, or open it as a project.",
                root.display()
            )));
        }
    } else if !location.is_dir() {
        return Err(ParseError::plain(
            "The location is not a folder that exists.",
        ));
    }
    let made = (|| -> std::io::Result<()> {
        std::fs::create_dir_all(&root)?;
        // What the project makes or keeps: models, weights that can be made runnable, workflows with their saved run
        // settings, and notebooks.
        for folder in [
            "artifacts/models",
            "artifacts/weights",
            "workflows/presets/train",
            "workflows/presets/evaluate",
            "workflows/presets/convert",
            "notebooks",
        ] {
            std::fs::create_dir_all(root.join(folder))?;
            std::fs::write(root.join(folder).join(".gitkeep"), "")?;
        }
        std::fs::write(root.join(".gitignore"), GITIGNORE)?;
        create(&root, &Manifest::new(name.trim()))?;
        Ok(())
    })();
    match made {
        Ok(()) => Ok(root),
        Err(e) => {
            undo(&root, existed);
            Err(ParseError::plain(format!(
                "The project folder could not be made: {e}"
            )))
        }
    }
}

/// Takes back what `init` made: the folder if it did not exist before, otherwise only its (new) contents, so a
/// folder that was there stays.
pub fn undo(root: &Path, existed_before: bool) {
    if existed_before {
        if let Ok(entries) = std::fs::read_dir(root) {
            for entry in entries.flatten() {
                let _ = std::fs::remove_dir_all(entry.path())
                    .or_else(|_| std::fs::remove_file(entry.path()));
            }
        }
    } else {
        let _ = std::fs::remove_dir_all(root);
    }
}

#[cfg(test)]
mod tests;
