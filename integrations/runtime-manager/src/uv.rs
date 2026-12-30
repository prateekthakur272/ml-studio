//! A project's own Python environment, made and changed with uv.
//!
//! Each project's environment is `<project>/.venv`, defined by a small uv project at the project's root, beside
//! `projectspec.yaml`: `pyproject.toml` (what it asked for), `uv.lock` and `uv.toml` (its own uv settings). They are
//! where editors and tools look for them. The root project itself is never built or installed (`--no-install-project`):
//! only what it depends on.
//! Python itself is one of uv's managed builds, kept in a folder shared by all projects (only the
//! interpreter is shared). Nothing on the machine is installed or changed: no shims, no system Python.
//! ML Studio's own libraries sit in a marked block of the project's dependencies (D-050).

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::time::Duration;

use regex::Regex;
use serde::{Deserialize, Serialize};
use supervisor::{ProcessType, SpawnRequest, Supervisor};
use tokio_util::sync::CancellationToken;
use ts_rs::TS;

use crate::error::{Result, RuntimeError};
use crate::exec::{capture, run};
use crate::interpreter::venv_python;

pub const PYTHON_VERSION: &str = "3.12";
/// Without it a notebook has no kernel, so it cannot be removed.
pub const REQUIRED: &[&str] = &["ipykernel"];
/// What a new environment gets besides ML Studio's own libraries.
pub const BASE: &[&str] = &[
    "ipykernel",
    "numpy",
    "pandas",
    "matplotlib",
    "pillow",
    "onnxruntime",
];
/// What the user may pick when creating one (a fixed list: a name is handed to a package installer).
pub const OPTIONAL: &[&str] = &[
    "torch",
    "torchvision",
    "scikit-learn",
    "scipy",
    "seaborn",
    "opencv-python-headless",
    "onnx",
];
pub const LLAMA: &str = "llama-cpp-python";
const MAX_REQUIREMENTS: usize = 50;
const TIMEOUT: Duration = Duration::from_secs(45 * 60);

const BLOCK_START: &str = "# >>> ML Studio runtime";
const BLOCK_END: &str = "# <<< end of ML Studio runtime";

/// The folder of the project's uv files: the project's own folder.
pub fn project_env_dir(root: &Path) -> PathBuf {
    root.to_path_buf()
}

pub fn find_tool(name: &str, dirs: &[PathBuf]) -> Option<PathBuf> {
    let file = if cfg!(windows) {
        format!("{name}.exe")
    } else {
        name.to_string()
    };
    dirs.iter().map(|d| d.join(&file)).find(|p| p.is_file())
}

/// PEP 503: how package names are compared.
pub fn normalise(name: &str) -> String {
    let mut out = String::new();
    let mut gap = false;
    for c in name.chars() {
        if matches!(c, '-' | '_' | '.') {
            gap = true;
        } else {
            if gap && !out.is_empty() {
                out.push('-');
            }
            gap = false;
            out.extend(c.to_lowercase());
        }
    }
    out
}

pub fn requirement_name(requirement: &str) -> String {
    let end = requirement
        .find(['[', '<', '>', '=', '!', '~', ' ', ';'])
        .unwrap_or(requirement.len());
    normalise(&requirement[..end])
}

fn name_pattern() -> &'static Regex {
    static R: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    R.get_or_init(|| Regex::new(r"^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?$").unwrap())
}

fn requirement_pattern() -> &'static Regex {
    static R: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    R.get_or_init(|| {
        let spec = r"(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9][A-Za-z0-9.*+!_-]*";
        Regex::new(&format!(
            r"^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?(?:\[[A-Za-z0-9._, -]+\])?\s*(?:{spec}(?:\s*,\s*{spec})*)?$"
        ))
        .unwrap()
    })
}

/// A package name with an optional version, and nothing else: never a link, a path or an option for uv.
pub fn validate_requirements(items: &[String]) -> Result<Vec<String>> {
    if items.is_empty() || items.len() > MAX_REQUIREMENTS {
        return Err(RuntimeError::Invalid(format!(
            "List 1 to {MAX_REQUIREMENTS} packages."
        )));
    }
    items
        .iter()
        .map(|item| {
            let text = item.trim();
            if text.len() > 200 || !requirement_pattern().is_match(text) {
                let shown: String = text.chars().take(60).collect();
                return Err(RuntimeError::Invalid(format!(
                    "'{shown}' is not a package name with an optional version, such as pandas>=2."
                )));
            }
            Ok(text.to_string())
        })
        .collect()
}

pub fn validate_names(items: &[String]) -> Result<Vec<String>> {
    if items.is_empty() || items.len() > MAX_REQUIREMENTS {
        return Err(RuntimeError::Invalid(format!(
            "List 1 to {MAX_REQUIREMENTS} packages."
        )));
    }
    items
        .iter()
        .map(|item| {
            let text = item.trim();
            if text.len() > 200 || !name_pattern().is_match(text) {
                let shown: String = text.chars().take(60).collect();
                return Err(RuntimeError::Invalid(format!(
                    "'{shown}' is not a package name."
                )));
            }
            Ok(text.to_string())
        })
        .collect()
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct EnvPackage {
    pub name: String,
    pub version: String,
    /// The project asked for it (the others are there because a package needs them).
    pub direct: bool,
    /// Part of ML Studio's own runtime: it stays.
    pub locked: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct EnvState {
    pub ready: bool,
    pub python: Option<String>,
    pub packages: Vec<EnvPackage>,
}

/// One project's environment and how to reach uv.
#[derive(Debug, Clone)]
pub struct ProjectEnv {
    pub root: PathBuf,
    pub uv: PathBuf,
    /// Where uv keeps the Pythons it downloads (shared by all projects).
    pub python_dir: PathBuf,
    /// ML Studio's libraries for the services, from the app's resources.
    pub runtime_requirements: Vec<String>,
    /// The Python the project asks for (`python.version` in `projectspec.yaml`, like `3.11`); `None` is [`PYTHON_VERSION`].
    pub python_version: Option<String>,
}

/// The minor version after `3.N`, for the upper bound of `requires-python`.
fn next_minor(version: &str) -> String {
    match version.split_once('.') {
        Some((major, minor)) => match minor.parse::<u32>() {
            Ok(n) => format!("{major}.{}", n + 1),
            Err(_) => version.to_string(),
        },
        None => version.to_string(),
    }
}

impl ProjectEnv {
    /// The Python this project's environment is made with.
    pub fn wanted_python(&self) -> &str {
        self.python_version.as_deref().unwrap_or(PYTHON_VERSION)
    }

    pub fn folder(&self) -> PathBuf {
        project_env_dir(&self.root)
    }
    /// `<project>/.venv`
    pub fn venv(&self) -> PathBuf {
        self.root.join(".venv")
    }
    pub fn python(&self) -> PathBuf {
        venv_python(&self.venv())
    }
    pub fn exists(&self) -> bool {
        self.python().is_file()
    }
    fn runtime_names(&self) -> BTreeSet<String> {
        self.runtime_requirements
            .iter()
            .map(|r| requirement_name(r))
            .collect()
    }

    /// The project's uv files, if it has none yet. Never overwritten: they are the project's.
    pub fn write_files(&self, packages: &[String]) -> Result<()> {
        let folder = self.folder();
        std::fs::create_dir_all(&folder)?;
        let pyproject = folder.join("pyproject.toml");
        if !pyproject.exists() {
            let owned = self.runtime_names();
            let wanted = self.wanted_python();
            let next = next_minor(wanted);
            let deps: Vec<String> = packages
                .iter()
                .filter(|p| !owned.contains(&requirement_name(p)))
                .map(|p| format!("    \"{p}\""))
                .collect();
            std::fs::write(
                &pyproject,
                format!(
                    "[project]\nname = \"mlstudio-project-env\"\nversion = \"0.0.0\"\n\
                     description = \"The Python environment of this ML Studio project\"\n\
                     requires-python = \">={wanted},<{next}\"\n\
                     dependencies = [\n{}{}]\n\n[tool.uv]\npackage = false\n",
                    deps.join(",\n"),
                    if deps.is_empty() { "" } else { ",\n" }
                ),
            )?;
        }
        let settings = folder.join("uv.toml");
        if !settings.exists() {
            std::fs::write(
                settings,
                "# This project's uv settings: https://docs.astral.sh/uv/reference/settings/\n\
                 # Change them here or in ML Studio (Python packages > Package sources).\n\
                 # index-url = \"https://pypi.org/simple\"\n\
                 # extra-index-url = [\"https://download.pytorch.org/whl/cpu\"]\n",
            )?;
        }
        Ok(())
    }

    /// Puts ML Studio's libraries in a marked block of the project's dependencies, rewritten on every sync.
    pub fn write_runtime_block(&self) -> Result<()> {
        let path = self.folder().join("pyproject.toml");
        let text = std::fs::read_to_string(&path)?;
        let lines: String = self
            .runtime_requirements
            .iter()
            .map(|r| format!("    \"{r}\",\n"))
            .collect();
        let block = format!(
            "    {BLOCK_START} (managed by ML Studio, rewritten when the environment is set up)\n{lines}    {BLOCK_END}\n"
        );
        let updated = if let (Some(start), Some(end)) =
            (text.find(BLOCK_START), text.find(BLOCK_END))
        {
            // from the start of the marker's line to the end of the closing marker's line
            let from = text[..start].rfind('\n').map_or(0, |i| i + 1);
            let to = text[end..].find('\n').map_or(text.len(), |i| end + i + 1);
            format!("{}{}{}", &text[..from], block, &text[to..])
        } else if let Some(open) = Regex::new(r"(?m)^dependencies\s*=\s*\[[ \t]*\n")
            .unwrap()
            .find(&text)
        {
            format!("{}{}{}", &text[..open.end()], block, &text[open.end()..])
        } else {
            return Err(RuntimeError::Failed(
                "This project's pyproject.toml does not list its dependencies one per line, so ML Studio \
                 cannot add its libraries. Restore the file, or delete pyproject.toml, uv.lock and .venv to start again."
                    .into(),
            ));
        };
        if updated != text {
            std::fs::write(path, updated)?;
        }
        Ok(())
    }

    /// The names of the packages the project asked for (ML Studio's own are not among them).
    pub fn direct(&self) -> Vec<String> {
        let Ok(text) = std::fs::read_to_string(self.folder().join("pyproject.toml")) else {
            return vec![];
        };
        let Ok(value) = text.parse::<toml::Table>() else {
            return vec![];
        };
        let owned = self.runtime_names();
        value
            .get("project")
            .and_then(|p| p.get("dependencies"))
            .and_then(|d| d.as_array())
            .map(|deps| {
                deps.iter()
                    .filter_map(|d| d.as_str())
                    .map(requirement_name)
                    .filter(|n| !owned.contains(n))
                    .collect()
            })
            .unwrap_or_default()
    }

    fn request(&self, args: Vec<String>) -> SpawnRequest {
        let mut request = SpawnRequest::new(ProcessType::Uv, self.uv.display().to_string())
            .args(args)
            .cwd(self.folder())
            .timeout(TIMEOUT)
            // This project's settings, not the user's and not another project's.
            .env(
                "UV_CONFIG_FILE",
                self.folder().join("uv.toml").display().to_string(),
            )
            .env("UV_PROJECT_ENVIRONMENT", self.venv().display().to_string())
            // Only Pythons uv manages itself, kept where ML Studio says; no shims anywhere.
            .env("UV_PYTHON_PREFERENCE", "only-managed")
            .env(
                "UV_PYTHON_INSTALL_DIR",
                self.python_dir.display().to_string(),
            )
            .env(
                "UV_PYTHON_BIN_DIR",
                self.python_dir.join("bin").display().to_string(),
            )
            .env("UV_NO_PROGRESS", "1")
            .env("NO_COLOR", "1");
        request.environment_profile = Some("uv".into());
        request.project_id = None;
        request
    }

    async fn uv(
        &self,
        supervisor: &Supervisor,
        args: Vec<String>,
        cancel: &CancellationToken,
        on_line: &mut (dyn FnMut(&str) + Send),
    ) -> Result<()> {
        if !self.uv.is_file() {
            return Err(RuntimeError::ToolMissing(
                "uv, the tool that manages Python packages, is missing. Get it from https://docs.astral.sh/uv/ \
                 and try again."
                    .into(),
            ));
        }
        let done = run(supervisor, self.request(args), cancel, |l| on_line(l)).await?;
        if done.success() {
            Ok(())
        } else {
            Err(RuntimeError::Failed(explain(&done.stderr, &done.stdout)))
        }
    }

    /// Makes the environment (and a Python for it) if there is none; installs what the project asks for.
    pub async fn sync(
        &self,
        supervisor: &Supervisor,
        extras: &[String],
        cancel: &CancellationToken,
        mut on_line: impl FnMut(&str) + Send,
    ) -> Result<EnvState> {
        if let Some(bad) = extras.iter().find(|e| !OPTIONAL.contains(&e.as_str())) {
            return Err(RuntimeError::Invalid(format!(
                "'{bad}' is not one of: {}.",
                OPTIONAL.join(", ")
            )));
        }
        let mut wanted: Vec<String> = BASE.iter().map(|s| s.to_string()).collect();
        wanted.extend(extras.iter().cloned());
        self.write_files(&wanted)?;
        self.write_runtime_block()?;
        if !self.exists() {
            on_line(&format!("Getting Python {}…", self.wanted_python()));
            self.uv(
                supervisor,
                vec![
                    "python".into(),
                    "install".into(),
                    self.wanted_python().into(),
                    "--no-bin".into(),
                ],
                cancel,
                &mut on_line,
            )
            .await?;
        }
        on_line("Setting up the packages…");
        self.uv(
            supervisor,
            vec![
                "sync".into(),
                "--no-install-project".into(),
                "--python".into(),
                self.wanted_python().into(),
                "--project".into(),
                self.folder().display().to_string(),
            ],
            cancel,
            &mut on_line,
        )
        .await?;
        self.state(supervisor).await
    }

    /// Installs what the project's `pyproject.toml` asks for when the environment is behind it (the person edited the
    /// file, or the project came from somewhere else with packages not installed here). Does nothing, and writes
    /// nothing, when it is up to date; returns whether it installed anything. The file is the person's: it is read, never
    /// changed.
    pub async fn install_declared(
        &self,
        supervisor: &Supervisor,
        cancel: &CancellationToken,
        mut on_line: impl FnMut(&str) + Send,
    ) -> Result<bool> {
        if !self.exists() || !self.folder().join("pyproject.toml").is_file() {
            return Ok(false);
        }
        let args = |check: bool| -> Vec<String> {
            let mut args: Vec<String> = vec!["sync".into(), "--no-install-project".into()];
            if check {
                args.push("--check".into());
            }
            args.extend([
                "--python".into(),
                self.wanted_python().into(),
                "--project".into(),
                self.folder().display().to_string(),
            ]);
            args
        };
        // `--check` exits non-zero when the environment is not what the project asks for.
        let mut quiet = |_: &str| {};
        if self
            .uv(supervisor, args(true), cancel, &mut quiet)
            .await
            .is_ok()
        {
            return Ok(false);
        }
        on_line("Installing the project's packages…");
        self.uv(supervisor, args(false), cancel, &mut on_line)
            .await?;
        Ok(true)
    }

    pub async fn add(
        &self,
        supervisor: &Supervisor,
        requirements: &[String],
        cancel: &CancellationToken,
        mut on_line: impl FnMut(&str) + Send,
    ) -> Result<EnvState> {
        let requirements = validate_requirements(requirements)?;
        self.need_files()?;
        let mut args = vec![
            "add".to_string(),
            "--no-install-project".into(),
            "--project".into(),
            self.folder().display().to_string(),
        ];
        args.extend(requirements.iter().cloned());
        if requirements.iter().any(|r| requirement_name(r) == LLAMA) {
            // PyPI has only its source, which needs a compiler: the project publishes built wheels.
            let index = if cfg!(target_os = "macos") {
                "metal"
            } else {
                "cpu"
            };
            args.push("--index".into());
            args.push(format!(
                "https://abetlen.github.io/llama-cpp-python/whl/{index}"
            ));
        }
        on_line(&format!("Adding {}", requirements.join(", ")));
        self.uv(supervisor, args, cancel, &mut on_line).await?;
        self.state(supervisor).await
    }

    pub async fn remove(
        &self,
        supervisor: &Supervisor,
        names: &[String],
        cancel: &CancellationToken,
        mut on_line: impl FnMut(&str) + Send,
    ) -> Result<EnvState> {
        let names = validate_names(names)?;
        let owned = self.runtime_names();
        let ours: Vec<&String> = names
            .iter()
            .filter(|n| owned.contains(&normalise(n)))
            .collect();
        if !ours.is_empty() {
            return Err(RuntimeError::Invalid(format!(
                "{} is part of ML Studio's own runtime, which runs on this environment, and stays.",
                ours.iter()
                    .map(|s| s.as_str())
                    .collect::<Vec<_>>()
                    .join(", ")
            )));
        }
        if let Some(n) = names
            .iter()
            .find(|n| REQUIRED.contains(&normalise(n).as_str()))
        {
            return Err(RuntimeError::Invalid(format!(
                "{n} is needed to run notebooks and stays."
            )));
        }
        self.need_files()?;
        let mut args = vec![
            "remove".to_string(),
            "--no-install-project".into(),
            "--project".into(),
            self.folder().display().to_string(),
        ];
        args.extend(names.iter().cloned());
        on_line(&format!("Removing {}", names.join(", ")));
        self.uv(supervisor, args, cancel, &mut on_line).await?;
        self.state(supervisor).await
    }

    fn need_files(&self) -> Result<()> {
        if self.folder().join("pyproject.toml").is_file() {
            Ok(())
        } else {
            Err(RuntimeError::Invalid(
                "This project has no Python environment yet. Create it first.".into(),
            ))
        }
    }

    /// What is installed, with the packages the project asked for and ML Studio's own marked.
    pub async fn state(&self, supervisor: &Supervisor) -> Result<EnvState> {
        if !self.exists() {
            return Ok(EnvState {
                ready: false,
                python: None,
                packages: vec![],
            });
        }
        let out = capture(
            supervisor,
            self.request(vec![
                "pip".into(),
                "list".into(),
                "--format".into(),
                "json".into(),
                "--python".into(),
                self.python().display().to_string(),
            ]),
        )
        .await?;
        if !out.success() {
            return Err(RuntimeError::Failed(format!(
                "The packages could not be listed: {}",
                out.reason()
            )));
        }
        #[derive(Deserialize)]
        struct Item {
            name: String,
            version: String,
        }
        let items: Vec<Item> = serde_json::from_str(out.stdout.trim().if_empty("[]"))
            .map_err(|e| RuntimeError::Failed(format!("The package list was not readable: {e}")))?;
        let direct: BTreeSet<String> = self.direct().into_iter().collect();
        let owned = self.runtime_names();
        let mut packages: Vec<EnvPackage> = items
            .into_iter()
            .map(|i| {
                let key = normalise(&i.name);
                EnvPackage {
                    direct: direct.contains(&key),
                    locked: owned.contains(&key),
                    name: i.name,
                    version: i.version,
                }
            })
            .collect();
        packages.sort_by_key(|p| (!p.direct, p.name.to_lowercase()));
        Ok(EnvState {
            ready: true,
            python: Some(self.python().display().to_string()),
            packages,
        })
    }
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

/// uv's own words for what went wrong: its "Because ..." explanation if it gave one, else its last line.
pub fn explain(stderr: &str, stdout: &str) -> String {
    // uv draws a tree in front of its explanation ("╰─▶ Because ..."): the words are what matter.
    let lines: Vec<&str> = stderr
        .lines()
        .chain(stdout.lines())
        .map(|l| l.trim().trim_start_matches(|c: char| !c.is_alphanumeric()))
        .filter(|l| !l.is_empty())
        .collect();
    if let Some(at) = lines.iter().position(|l| l.starts_with("Because ")) {
        let reason: Vec<&str> = lines[at..].iter().copied().take(4).collect();
        return reason.join(" ");
    }
    lines
        .iter()
        .rev()
        .find(|l| !l.starts_with("hint:"))
        .or(lines.last())
        .map(|l| l.trim_start_matches("error: ").to_string())
        .unwrap_or_else(|| "uv gave no reason".into())
}
