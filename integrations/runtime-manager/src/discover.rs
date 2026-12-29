//! Finding the interpreters a project could use. Everything found is probed,
//! so the list shows what each one really is; what cannot run is left out.

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::Deserialize;
use supervisor::{ProcessType, SpawnRequest, Supervisor};

use crate::exec::capture;
use crate::interpreter::{probe, venv_python, Interpreter, InterpreterKind, ProbeCache};
use crate::uv::{find_tool, project_env_dir};

/// What may be searched, so tests (and the user) control where.
#[derive(Debug, Clone, Default)]
pub struct Sources {
    /// Folders searched for `python`, `python3`, `python3.N` (normally PATH).
    pub path_dirs: Vec<PathBuf>,
    /// Look for Conda environments with `conda env list --json`.
    pub conda: bool,
    /// Look for uv's own Pythons with `uv python list`.
    pub uv_pythons: bool,
}

impl Sources {
    pub fn from_environment() -> Self {
        let dirs = std::env::var_os("PATH")
            .map(|p| std::env::split_paths(&p).collect())
            .unwrap_or_default();
        Self {
            path_dirs: dirs,
            conda: true,
            uv_pythons: true,
        }
    }
}

fn names_in(dir: &Path) -> Vec<PathBuf> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return vec![];
    };
    let mut found: Vec<PathBuf> = entries
        .filter_map(|e| e.ok())
        .map(|e| e.path())
        .filter(|p| {
            let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
            let name = name.strip_suffix(".exe").unwrap_or(name);
            name == "python"
                || name == "python3"
                || (name.starts_with("python3.") && name[8..].chars().all(|c| c.is_ascii_digit()))
        })
        .collect();
    found.sort();
    found
}

#[derive(Deserialize)]
struct CondaList {
    envs: Vec<String>,
}

#[derive(Deserialize)]
struct UvPython {
    path: Option<String>,
}

/// Every usable interpreter for the project at `root`, project ones first.
pub async fn discover(
    supervisor: &Supervisor,
    cache: &ProbeCache,
    root: &Path,
    sources: &Sources,
) -> Vec<Interpreter> {
    let mut candidates: Vec<(PathBuf, InterpreterKind, Option<String>)> = vec![];
    let uv_env = venv_python(&project_env_dir(root).join(".venv"));
    candidates.push((
        uv_env,
        InterpreterKind::Uv,
        Some("this project's environment".into()),
    ));
    for folder in [".venv", "venv", "env"] {
        candidates.push((
            venv_python(&root.join(folder)),
            InterpreterKind::Venv,
            Some(folder.into()),
        ));
    }
    if sources.conda {
        if let Some(conda) = find_tool("conda", &sources.path_dirs) {
            let request = SpawnRequest::new(ProcessType::Conda, conda.display().to_string())
                .args(["env", "list", "--json"])
                .timeout(Duration::from_secs(20));
            if let Ok(out) = capture(supervisor, request).await {
                if let Ok(list) = serde_json::from_str::<CondaList>(&out.stdout) {
                    for env in list.envs {
                        let name = Path::new(&env)
                            .file_name()
                            .map(|n| n.to_string_lossy().into_owned());
                        let python = if cfg!(windows) {
                            Path::new(&env).join("python.exe")
                        } else {
                            Path::new(&env).join("bin").join("python")
                        };
                        candidates.push((
                            python,
                            InterpreterKind::Conda,
                            name.map(|n| format!("conda: {n}")),
                        ));
                    }
                }
            }
        }
    }
    for dir in &sources.path_dirs {
        for path in names_in(dir) {
            candidates.push((path, InterpreterKind::System, None));
        }
    }
    if sources.uv_pythons {
        if let Some(uv) = find_tool("uv", &sources.path_dirs) {
            let request = SpawnRequest::new(ProcessType::Uv, uv.display().to_string())
                .args([
                    "python",
                    "list",
                    "--only-installed",
                    "--output-format",
                    "json",
                ])
                .timeout(Duration::from_secs(20));
            if let Ok(out) = capture(supervisor, request).await {
                if let Ok(list) = serde_json::from_str::<Vec<UvPython>>(&out.stdout) {
                    for item in list.into_iter().filter_map(|i| i.path) {
                        candidates.push((
                            PathBuf::from(item),
                            InterpreterKind::System,
                            Some("managed by uv".into()),
                        ));
                    }
                }
            }
        }
    }

    let mut seen = BTreeSet::new();
    let mut found = vec![];
    for (path, kind, hint) in candidates {
        if !path.is_file() {
            continue;
        }
        // Two names for one interpreter (python, python3, a shim) are listed once.
        let canonical = std::fs::canonicalize(&path).unwrap_or(path.clone());
        let identity = if kind == InterpreterKind::System {
            canonical
        } else {
            path.clone()
        };
        if !seen.insert(identity) {
            continue;
        }
        match probe(supervisor, cache, &path, kind, hint.as_deref()).await {
            Ok(interpreter) => found.push(interpreter),
            Err(error) => {
                tracing::debug!(%error, path = %path.display(), "not a usable interpreter")
            }
        }
    }
    found
}
