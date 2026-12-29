//! The project manifest `mlstudio.yaml`. See the README.

use std::collections::BTreeMap;
use std::fmt;
use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

pub const FILE: &str = "mlstudio.yaml";
pub const VERSION: u32 = 1;

#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct PythonSection {
    /// The interpreter the project's services and runs use (relative to the project, or absolute).
    #[serde(default)]
    #[ts(optional)]
    pub interpreter: Option<String>,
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
    #[serde(default)]
    #[ts(optional)]
    pub python: Option<PythonSection>,
    #[serde(default)]
    pub sandbox: Option<SandboxSection>,
    /// Dataset names and where they are.
    #[serde(default)]
    pub datasets: BTreeMap<String, String>,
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
    /// Datasets the manifest declares that are **outside the project** (a full path, or one that climbs out with `..`),
    /// as written. Declaring a name does nothing by itself, but mounting it here lets the project read that place.
    pub datasets: Vec<String>,
}

impl Grants {
    pub fn is_empty(&self) -> bool {
        self.interpreter.is_none()
            && !self.network
            && self.readable.is_empty()
            && self.datasets.is_empty()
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

    pub fn from_yaml(e: &serde_yaml_ng::Error) -> Self {
        let loc = e.location();
        // The library's text repeats the position; the position is kept apart.
        let message = e.to_string();
        let message = message
            .split(" at line ")
            .next()
            .unwrap_or(&message)
            .to_string();
        Self {
            message,
            line: loc.as_ref().map(|l| l.line()),
            column: loc.as_ref().map(|l| l.column()),
        }
    }
}

fn name_ok(name: &str) -> bool {
    !name.trim().is_empty() && name.len() <= 120 && !name.contains('\n')
}

fn dataset_name_ok(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 40
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

fn path_ok(p: &str) -> bool {
    !p.trim().is_empty() && !p.contains('\0')
}

impl Manifest {
    pub fn new(name: &str) -> Self {
        Self {
            version: VERSION,
            name: name.to_string(),
            python: None,
            sandbox: None,
            datasets: BTreeMap::new(),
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
        for (name, path) in &self.datasets {
            if !dataset_name_ok(name) {
                return Err(ParseError::plain(format!(
                    "The dataset name \"{name}\" is 1 to 40 letters, digits, - or _."
                )));
            }
            if !path_ok(path) {
                return Err(ParseError::plain(format!(
                    "The dataset \"{name}\" needs a path."
                )));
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
        let mut datasets: Vec<String> = self
            .datasets
            .values()
            .filter(|p| leaves_the_project(p))
            .cloned()
            .collect();
        datasets.sort();
        datasets.dedup();
        Grants {
            interpreter: self.python.as_ref().and_then(|p| p.interpreter.clone()),
            network: self.sandbox.as_ref().is_some_and(|s| s.network),
            readable,
            datasets,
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

    /// The datasets the manifest names, with their paths made full (relative ones are in the project).
    pub fn declared_datasets(&self, root: &Path) -> BTreeMap<String, PathBuf> {
        self.datasets
            .iter()
            .map(|(name, path)| (name.clone(), resolve(root, path)))
            .collect()
    }
}

/// Whether a path as written points outside the project: a full path, or one that climbs out with `..`.
pub fn leaves_the_project(path: &str) -> bool {
    Path::new(path).is_absolute()
        || Path::new(path)
            .components()
            .any(|c| matches!(c, Component::ParentDir))
}

pub fn parse(text: &str) -> Result<Manifest, ParseError> {
    let manifest: Manifest =
        serde_yaml_ng::from_str(text).map_err(|e| ParseError::from_yaml(&e))?;
    manifest.check()?;
    Ok(manifest)
}

pub fn to_yaml(manifest: &Manifest) -> String {
    // Written by hand, not serialised: only the sections that are used appear, in a fixed, readable order.
    let scalar = |text: &str| {
        serde_yaml_ng::to_string(text)
            .unwrap_or_default()
            .trim_end()
            .to_string()
    };
    let mut out = String::from("# The definition of this ML Studio project. Edit it by hand; the app does not rewrite it.\n");
    out.push_str(&format!(
        "version: {}\nname: {}\n",
        manifest.version,
        scalar(&manifest.name)
    ));
    if let Some(interpreter) = manifest
        .python
        .as_ref()
        .and_then(|p| p.interpreter.as_deref())
    {
        out.push_str(&format!(
            "python:\n  interpreter: {}\n",
            scalar(interpreter)
        ));
    }
    if let Some(sandbox) = &manifest.sandbox {
        out.push_str(&format!("sandbox:\n  network: {}\n", sandbox.network));
        if !sandbox.readable.is_empty() {
            let items: Vec<String> = sandbox.readable.iter().map(|p| scalar(p)).collect();
            out.push_str(&format!("  readable: [{}]\n", items.join(", ")));
        }
    }
    if !manifest.datasets.is_empty() {
        out.push_str("datasets:\n");
        for (name, path) in &manifest.datasets {
            out.push_str(&format!("  {}: {}\n", scalar(name), scalar(path)));
        }
    }
    out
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
            file.write_all(to_yaml(manifest).as_bytes())?;
            Ok(true)
        }
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(false),
        Err(e) => Err(e),
    }
}

/// A path as a full path: full ones stay, others are relative to the project. `.` and `a/..` are folded away.
pub fn resolve(root: &Path, value: &str) -> PathBuf {
    let joined = if Path::new(value).is_absolute() {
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
const GITIGNORE: &str = "# The project's Python environment and the folders of its runs (checkpoints, logs) are made again or are large\n.venv/\nruns/\n__pycache__/\n.ipynb_checkpoints/\n";

/// Makes the project folder `<location>/<name>` and starts it: `mlstudio.yaml`, `workflows/`, `.gitignore`.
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
        std::fs::create_dir_all(root.join("workflows"))?;
        std::fs::write(root.join("workflows").join(".gitkeep"), "")?;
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
