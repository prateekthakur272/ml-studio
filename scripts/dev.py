#!/usr/bin/env python3
"""Developer tasks for every project: setup | gen | format | lint | test | build  [project ...]
                                   run                                (the app, with hot reload)

    python3 scripts/dev.py test                  all projects, libraries first
    python3 scripts/dev.py test crates/supervisor desktop-experimental

All developer scripts live here; the projects themselves contain none. Each project is built and
tested on its own, with only what it declares as a dependency beside it (scripts/check_boundaries.py).
"""

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

ROOT = Path(__file__).resolve().parents[1]

CRATE = {
    "setup": [["cargo", "fetch"]],
    # The tests write the TypeScript types into packages/shared-types.
    "gen": [["cargo", "test", "--quiet"]],
    "format": [["cargo", "fmt"]],
    "lint": [["cargo", "fmt", "--check"], ["cargo", "clippy", "--all-targets", "--", "-D", "warnings"]],
    "test": [["cargo", "test"]],
    "build": [["cargo", "build"]],
}
TYPES = {
    "setup": [["pnpm", "install"]],
    "gen": [],  # src/generated is written by the crates' `gen`, never by hand
    "format": [],
    "lint": [["pnpm", "typecheck"]],
    "test": [["pnpm", "test"]],
    "build": [["pnpm", "typecheck"]],
}
# Tauri project: pnpm at its root, cargo in src-tauri/.
DESKTOP = {
    "setup": [(".", ["pnpm", "install"]), (".", ["pnpm", "build:web"])],
    "gen": [("src-tauri", ["cargo", "test", "--quiet"])],
    "format": [("src-tauri", ["cargo", "fmt"])],
    "lint": [
        ("src-tauri", ["cargo", "fmt", "--check"]),
        ("src-tauri", ["cargo", "clippy", "--all-targets", "--", "-D", "warnings"]),
        (".", ["pnpm", "typecheck"]),
    ],
    "test": [("src-tauri", ["cargo", "test"]), (".", ["pnpm", "test"])],
    "build": [(".", ["pnpm", "build"])],
}

# In dependency order: libraries and integrations before the app that uses them. `runtime` runs its own tasks.
PROJECTS = {
    "runtime": None,
    "crates/supervisor": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/studio-core": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "integrations/runtime-manager": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/workers": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/files": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/monitor": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/workflows": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/registry": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/projectfile": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/sandbox": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "integrations/git": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "integrations/devtools": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "integrations/jupyter": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "packages/shared-types": {k: [(".", c) for c in v] for k, v in TYPES.items()},
    "crates/studio-host": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/studio-mcp": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "crates/studio-bridge": {k: [(".", c) for c in v] for k, v in CRATE.items()},
    "desktop-experimental": DESKTOP,
}
COMMANDS = ("setup", "gen", "format", "lint", "test", "build")


def run_project(project: str, command: str) -> None:
    print(f"== {project}: {command}", flush=True)
    steps = PROJECTS[project]
    if steps is None:
        import runtime_tasks

        try:
            runtime_tasks.COMMANDS[command]()
        except subprocess.CalledProcessError as error:
            sys.exit(error.returncode)
        return
    for folder, args in steps[command]:
        print("+", " ".join(args), flush=True)
        if subprocess.run(args, cwd=ROOT / project / folder, check=False).returncode:
            sys.exit(1)


def run_app() -> None:
    """The app with hot reload, told where the runtime's code is (the app never searches for it)."""
    import os

    env = {**os.environ, "ML_STUDIO_RUNTIME": str(ROOT / "runtime")}
    # A Python with the services' libraries (and the tools to build the executable), made by `scripts/dev.py setup runtime`;
    # used when running from source. A release runs the services from the native executable instead. Not a project's Python.
    venv_python = ROOT / "runtime" / ".venv" / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    if venv_python.is_file():
        env.setdefault("ML_STUDIO_PYTHON", str(venv_python))
    sys.exit(subprocess.run(["pnpm", "dev"], cwd=ROOT / "desktop-experimental", env=env, check=False).returncode)


if __name__ == "__main__":
    if sys.argv[1:] == ["run"]:
        run_app()
    command, *chosen = sys.argv[1:] or [""]
    unknown = [p for p in chosen if p not in PROJECTS]
    if command not in COMMANDS or unknown:
        sys.exit(__doc__ + (f"\nunknown project: {', '.join(unknown)}\n" if unknown else ""))
    if command == "lint" and not chosen:
        if subprocess.run([sys.executable, str(ROOT / "scripts" / "check_boundaries.py")]).returncode:
            sys.exit(1)
    for project in chosen or PROJECTS:
        run_project(project, command)
