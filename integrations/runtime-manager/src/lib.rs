//! Python runtime management: which interpreter a project uses and the project's own environment.
//! (docs/rewrite/python-runtime.md). Every process it starts goes through the supervisor.

mod discover;
mod error;
mod exec;
mod interpreter;
mod ruff;
mod uv;

pub use discover::{discover, Sources};
pub use error::{Result, RuntimeError};
pub use exec::{capture, capture_with_input, run, Captured};
pub use interpreter::{probe, venv_python, Interpreter, InterpreterKind, ProbeCache};
pub use ruff::{format as ruff_format, lint as ruff_lint, parse_diagnostics, Diagnostic, Severity};
pub use uv::{
    explain, find_tool, normalise, project_env_dir, requirement_name, validate_names,
    validate_requirements, EnvPackage, EnvState, ProjectEnv, BASE, OPTIONAL, PYTHON_VERSION,
    REQUIRED,
};

#[cfg(test)]
mod tests;
