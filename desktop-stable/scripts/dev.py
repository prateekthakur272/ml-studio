#!/usr/bin/env python3
"""UI developer tasks: setup | format | lint | test | build | run | release.

`run` builds the host library (../crates/studio-bridge, Rust) and starts the app against the repository's runtime:
it sets ML_STUDIO_BRIDGE, ML_STUDIO_RUNTIME and ML_STUDIO_PYTHON (`python scripts/dev.py setup runtime` makes the
runtime's Python). `release` needs the host library and the runtime in bundle/.

The app talks to the Python runtime only through that library (crates/studio-host); it has no generated code of its
own and starts no server.
"""

import platform
import shutil
import subprocess
import sys
from pathlib import Path

UI = Path(__file__).resolve().parents[1]
CONTRACTS = UI.parent / "contracts"
DOMAIN = UI / "packages" / "domain"
IPC = UI / "packages" / "ipc_client"
GRAPH_VIEW = UI / "packages" / "graph_view"
WINDOWS = platform.system() == "Windows"
# Pinned tools, fetched by uv; the UI has no Python environment of its own.
RUFF = "ruff==0.17.7"


def run(*command, cwd=UI):
    executable = shutil.which(str(command[0])) or str(command[0])
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run([executable, *map(str, command[1:])], cwd=cwd, check=True)


def setup():
    run("flutter", "pub", "get")


def _dart_sources():
    dirs = [UI / "lib", UI / "test", UI / "integration_test"]
    dirs += [p / sub for p in (DOMAIN, IPC, GRAPH_VIEW) for sub in ("lib", "test")]
    return sorted(f for d in dirs for f in d.rglob("*.dart") if "generated" not in f.parts)


def _ruff(*arguments):
    run("uv", "run", "--no-project", "--with", RUFF, "ruff", *arguments, "scripts")


def format_code(check=False):
    flags = ["--output=none", "--set-exit-if-changed"] if check else []
    run("dart", "format", *flags, *_dart_sources())
    _ruff("format", "--line-length", "100", *(["--check"] if check else []))


def lint():
    format_code(check=True)
    run("flutter", "analyze")
    _ruff("check", "--line-length", "100")


def test():
    for package in (DOMAIN, IPC):
        run("dart", "test", cwd=package)
    run("flutter", "test", cwd=GRAPH_VIEW)
    run("flutter", "test")


def build(mode="--debug"):
    target = {"Darwin": "macos", "Windows": "windows", "Linux": "linux"}[platform.system()]
    run("flutter", "build", target, mode)


def run_app():
    """Builds the host library and runs the app against the repository's runtime."""
    import os

    bridge = UI.parent / "crates" / "studio-bridge"
    run("cargo", "build", cwd=bridge)
    runtime = UI.parent / "runtime"
    python = runtime / ".venv" / ("Scripts" if WINDOWS else "bin") / ("python.exe" if WINDOWS else "python")
    if not python.is_file():
        sys.exit(f"The runtime has no Python yet: {python} (run `python scripts/dev.py setup runtime` at the top).")
    target = {"Darwin": "macos", "Windows": "windows", "Linux": "linux"}[platform.system()]
    library = {"Darwin": "libmlstudio_bridge.dylib", "Windows": "mlstudio_bridge.dll", "Linux": "libmlstudio_bridge.so"}[platform.system()]
    os.environ.update(
        ML_STUDIO_BRIDGE=str(bridge / "target" / "debug" / library),
        ML_STUDIO_RUNTIME=str(runtime),
        ML_STUDIO_PYTHON=str(python),
    )
    run("flutter", "run", "-d", target)


def release():
    build("--release")


COMMANDS = {
    "setup": setup,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
    "run": run_app,
    "release": release,
}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        COMMANDS[sys.argv[1]]()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
