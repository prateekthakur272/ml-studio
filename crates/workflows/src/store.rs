//! Workflows as JSON files in one folder (`<project>/workflows/`), one file per workflow: `<name>.json`.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use serde::Serialize;
use ts_rs::TS;

use crate::json::{from_json, to_json, FileError};
use crate::model::{valid_name, validate, Workflow};

const EXT: &str = ".json";

/// A workflow file that could not be used, and why. Listed, not hidden: a typo must be visible.
#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FileProblem {
    pub file: String,
    pub message: String,
    #[ts(type = "number | null")]
    pub line: Option<usize>,
    #[ts(type = "number | null")]
    pub column: Option<usize>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Listing {
    pub workflows: Vec<Workflow>,
    pub problems: Vec<FileProblem>,
}

fn file(dir: &Path, name: &str) -> Result<PathBuf, String> {
    if !valid_name(name) {
        return Err("The name is 1 to 60 letters, digits, spaces, - or _.".into());
    }
    Ok(dir.join(format!("{name}{EXT}")))
}

fn io_message(e: io::Error) -> String {
    format!("The workflow file could not be used: {e}")
}

/// Saves a checked workflow (whole-or-nothing: written beside, then renamed over).
pub fn save(dir: &Path, workflow: &Workflow) -> Result<(), String> {
    let problems = validate(workflow);
    if !problems.is_empty() {
        return Err(problems.join(" "));
    }
    let target = file(dir, &workflow.name)?;
    fs::create_dir_all(dir).map_err(io_message)?;
    let temp = target.with_extension("json.part");
    fs::write(&temp, to_json(workflow)).map_err(io_message)?;
    fs::rename(&temp, &target).map_err(io_message)
}

fn read(path: &Path, name: &str) -> Result<Workflow, FileError> {
    let text = fs::read_to_string(path).map_err(|e| FileError {
        message: format!("The file cannot be read: {e}"),
        line: None,
        column: None,
    })?;
    let workflow = from_json(name, &text)?;
    let problems = validate(&workflow);
    if problems.is_empty() {
        Ok(workflow)
    } else {
        Err(FileError {
            message: problems.join(" "),
            line: None,
            column: None,
        })
    }
}

pub fn load(dir: &Path, name: &str) -> Result<Workflow, String> {
    let path = file(dir, name)?;
    if !path.exists() {
        return Err(format!("There is no workflow called \"{name}\"."));
    }
    read(&path, name).map_err(|e| format!("The workflow \"{name}\" cannot be used: {e}"))
}

/// Every workflow file in the folder: the good ones by name, and the ones that cannot be used with the reason
/// and the line.
pub fn list(dir: &Path) -> Listing {
    let mut workflows = vec![];
    let mut problems = vec![];
    let Ok(entries) = fs::read_dir(dir) else {
        return Listing {
            workflows,
            problems,
        };
    };
    let mut names: Vec<String> = entries
        .filter_map(Result::ok)
        .filter_map(|e| {
            e.file_name()
                .to_string_lossy()
                .strip_suffix(EXT)
                .map(String::from)
        })
        .collect();
    names.sort_by_key(|n| n.to_lowercase());
    for name in names {
        let file_name = format!("{name}{EXT}");
        if !valid_name(&name) {
            problems.push(FileProblem {
                file: file_name,
                message: "The file name is not a valid workflow name (1 to 60 letters, digits, spaces, - or _).".into(),
                line: None,
                column: None,
            });
            continue;
        }
        match read(&dir.join(&file_name), &name) {
            Ok(w) => workflows.push(w),
            Err(e) => problems.push(FileProblem {
                file: file_name,
                message: e.message,
                line: e.line,
                column: e.column,
            }),
        }
    }
    Listing {
        workflows,
        problems,
    }
}

pub fn delete(dir: &Path, name: &str) -> Result<(), String> {
    match fs::remove_file(file(dir, name)?) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(io_message(e)),
    }
}
