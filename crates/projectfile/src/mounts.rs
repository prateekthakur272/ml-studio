//! The project's mounts, in `projectspec.json` under `mounts`: datasets such as COCO (`datasets:`) and folders of sample
//! data for testing (`dir:`). A mount is a place where data is; the data stays there, read-only, and is never copied into
//! the project. Notebooks and runs reach a mount by its name, which is the folder's name unless the entry says another:
//!
//! ```json
//! { "mounts": {
//!     "datasets": ["/data/coco", { "name": "faces", "path": "/data/some-faces-v2" }],
//!     "dir": ["/data/samples"] } }
//! ```
//!
//! `/data/coco` is named `coco`; an entry with a `name` has a name of its own.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::{leaves_the_project, resolve, ParseError};

/// One mount: a path, or a path with a name of its own.
#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(untagged)]
#[ts(export)]
pub enum MountEntry {
    Path(String),
    Named(NamedMount),
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct NamedMount {
    pub name: String,
    pub path: String,
}

/// What is under `mounts:`.
#[derive(Debug, Clone, Default, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
#[ts(export)]
pub struct MountsSection {
    #[serde(default)]
    pub datasets: Vec<MountEntry>,
    #[serde(default)]
    pub dir: Vec<MountEntry>,
}

/// What the section names: each a name and a path as written (relative paths are in the project).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Mounts {
    pub datasets: BTreeMap<String, String>,
    pub directories: BTreeMap<String, String>,
}

/// A mount's name: 1 to 40 letters, digits, `-` or `_`.
pub fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 40
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

/// The name a path gets when the entry gives none: its last folder's name, with anything but letters, digits, `-` and `_`
/// made `-`.
pub fn name_of_path(path: &str, fallback: &str) -> String {
    let trimmed = path.trim_end_matches(['/', '\\']);
    let base = trimmed.rsplit(['/', '\\']).next().unwrap_or("");
    let cleaned: String = base
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '-'
            }
        })
        .collect();
    let cleaned: String = cleaned.trim_matches('-').chars().take(40).collect();
    if cleaned.is_empty() {
        fallback.to_string()
    } else {
        cleaned
    }
}

fn path_of(entry: &MountEntry) -> &str {
    match entry {
        MountEntry::Path(path) => path,
        MountEntry::Named(named) => &named.path,
    }
}

/// The entries' names and paths. Names given in the file come first; the others take their folder's name, and a second
/// folder with the same name gets `-2`, `-3`, ... in the order they are listed.
fn resolve_names(
    kind: &str,
    entries: &[MountEntry],
    fallback: &str,
) -> Result<BTreeMap<String, String>, ParseError> {
    let mut out: BTreeMap<String, String> = BTreeMap::new();
    for entry in entries {
        let path = path_of(entry);
        if path.trim().is_empty() || path.contains('\0') {
            return Err(ParseError::plain(format!(
                "A {kind} mount needs a path (in `mounts`)."
            )));
        }
        if let MountEntry::Named(named) = entry {
            if !valid_name(&named.name) {
                return Err(ParseError::plain(format!(
                    "The {kind} name \"{}\" is 1 to 40 letters, digits, - or _.",
                    named.name
                )));
            }
            if out.insert(named.name.clone(), named.path.clone()).is_some() {
                return Err(ParseError::plain(format!(
                    "The {kind} name \"{}\" is used twice.",
                    named.name
                )));
            }
        }
    }
    let reserved: BTreeSet<String> = out.keys().cloned().collect();
    for entry in entries {
        if let MountEntry::Path(path) = entry {
            let base = name_of_path(path, fallback);
            let mut name = base.clone();
            let mut n = 2;
            while out.contains_key(&name) || reserved.contains(&name) {
                let suffix = format!("-{n}");
                let keep: String = base.chars().take(40 - suffix.len()).collect();
                name = format!("{keep}{suffix}");
                n += 1;
            }
            out.insert(name, path.clone());
        }
    }
    Ok(out)
}

/// The entries for these names, as short as they can be: a path alone when its folder's name is the name, else a path
/// with its name. Reading them back gives the same names.
fn entries_for(map: &BTreeMap<String, String>, fallback: &str) -> Vec<MountEntry> {
    map.iter()
        .map(|(name, path)| {
            if &name_of_path(path, fallback) == name {
                MountEntry::Path(path.clone())
            } else {
                MountEntry::Named(NamedMount {
                    name: name.clone(),
                    path: path.clone(),
                })
            }
        })
        .collect()
}

impl Mounts {
    /// What a section names (nothing when there is none), or why it cannot be used.
    pub fn of(section: Option<&MountsSection>) -> Result<Self, ParseError> {
        let Some(section) = section else {
            return Ok(Self::default());
        };
        Ok(Self {
            datasets: resolve_names("dataset", &section.datasets, "dataset")?,
            directories: resolve_names("directory", &section.dir, "dir")?,
        })
    }

    /// The datasets with their paths made full (relative ones are in the project).
    pub fn dataset_paths(&self, root: &Path) -> BTreeMap<String, PathBuf> {
        self.datasets
            .iter()
            .map(|(name, path)| (name.clone(), resolve(root, path)))
            .collect()
    }

    pub fn directory_paths(&self, root: &Path) -> BTreeMap<String, PathBuf> {
        self.directories
            .iter()
            .map(|(name, path)| (name.clone(), resolve(root, path)))
            .collect()
    }

    /// The paths, as written, that point outside the project (sorted): what needs approval.
    pub fn outside(entries: &BTreeMap<String, String>) -> Vec<String> {
        let mut out: Vec<String> = entries
            .values()
            .filter(|p| leaves_the_project(p))
            .cloned()
            .collect();
        out.sort();
        out.dedup();
        out
    }

    /// The section that names exactly these mounts.
    pub fn section(&self) -> Option<MountsSection> {
        if self.datasets.is_empty() && self.directories.is_empty() {
            return None;
        }
        Some(MountsSection {
            datasets: entries_for(&self.datasets, "dataset"),
            dir: entries_for(&self.directories, "dir"),
        })
    }
}

/// The project's mounts. A project with no file, or no `mounts:` in it, mounts nothing; a file that cannot be used is an
/// error saying why.
pub fn load(root: &Path) -> Result<Mounts, ParseError> {
    Mounts::of(crate::load(root)?.and_then(|m| m.mounts).as_ref())
}

fn write(root: &Path, change: impl FnOnce(&mut Mounts)) -> std::io::Result<()> {
    let io = |e: ParseError| std::io::Error::other(e.message);
    // A folder with no project file gets one (named by its folder), so there is somewhere to write.
    if crate::load(root).map_err(io)?.is_none() {
        let name = root
            .file_name()
            .map(|n| n.to_string_lossy().to_string())
            .filter(|n| !n.trim().is_empty())
            .unwrap_or_else(|| "Project".into());
        crate::create(root, &crate::Manifest::new(&name))?;
    }
    crate::update(root, |m| {
        let mut mounts = Mounts::of(m.mounts.as_ref()).unwrap_or_default();
        change(&mut mounts);
        m.mounts = mounts.section();
    })
    .map(|_| ())
    .map_err(io)
}

/// Makes these the project's datasets (the sample folders are kept as they are).
pub fn write_datasets(root: &Path, datasets: &BTreeMap<String, String>) -> std::io::Result<()> {
    write(root, |m| m.datasets = datasets.clone())
}

/// Makes these the project's sample folders (the datasets are kept as they are).
pub fn write_directories(
    root: &Path,
    directories: &BTreeMap<String, String>,
) -> std::io::Result<()> {
    write(root, |m| m.directories = directories.clone())
}
