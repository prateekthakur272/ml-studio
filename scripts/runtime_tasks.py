#!/usr/bin/env python3
"""Runtime developer tasks (called by scripts/dev.py): setup | gen | format | lint | test | build.

`build` writes build/dist/: `python/` (the app's own Python and the services' libraries), `runtime/` (ML Studio's own
source and scripts) and `uv/`: what a release carries under `resources/`. No frozen executable is made.

This component needs only this folder and ../contracts. It never reads the UI.
"""

import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "runtime"
CONTRACTS = ROOT / "contracts"
WINDOWS = platform.system() == "Windows"
VENV_BIN = RUNTIME / ".venv" / ("Scripts" if WINDOWS else "bin")
DIST = RUNTIME / "build" / "dist"


def run(*command, cwd=RUNTIME):
    executable = shutil.which(str(command[0])) or str(command[0])
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run([executable, *map(str, command[1:])], cwd=cwd, check=True)


def tool(name):
    return VENV_BIN / (name + (".exe" if WINDOWS else ""))


def setup():
    run("uv", "sync", "--locked", "--python", "3.12")


def gen():
    """Regenerates the Python bindings from ../contracts/proto."""
    out = RUNTIME / "generated"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    proto = CONTRACTS / "proto"
    run(
        tool("python"), "-m", "grpc_tools.protoc", f"-I{proto}",
        f"--python_out={out}", f"--grpc_python_out={out}",
        *sorted(p.relative_to(proto).as_posix() for p in proto.rglob("*.proto")),
    )  # fmt: skip


def format_code(check=False):
    run(tool("ruff"), "format", *(["--check"] if check else []), ".")


def lint():
    format_code(check=True)
    run(tool("ruff"), "check", ".")


def test():
    run(tool("python"), "-m", "pytest", "-q")


def build(dist=None):
    """Collects what a release carries of the runtime, in the folders the host looks in (`resources/<name>`):
    `python/` the app's own Python with the services' libraries (a project never sees it), `runtime/` ML Studio's own
    code and its scripts (the services run from it on the app's Python; the scripts on a project's), and `uv/`."""
    global DIST
    if dist is not None:
        DIST = Path(dist)
    shutil.rmtree(DIST, ignore_errors=True)
    DIST.mkdir(parents=True)
    bundle_uv()
    bundle_source()
    bundle_python()


def bundle_source():
    """The runtime's own code as plain files: the services start from it on the app's Python, and `scripts/` is what
    runs on a project's Python (training, evaluation, converting and loading model files)."""
    target = DIST / "runtime"
    target.mkdir(parents=True)
    for name in ("adapters", "services", "generated", "scripts"):
        shutil.copytree(
            RUNTIME / name,
            target / name,
            ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "tests"),
        )
    shutil.copy2(RUNTIME / "run_service.py", target / "run_service.py")
    print("+ bundled the runtime's source and scripts", flush=True)


def bundle_python():
    """The app's own Python: a standalone, relocatable CPython (the one uv fetches) with exactly the libraries the
    services lock in `runtime/uv.lock`, and nothing of a project's. A project makes its own environment; the two never
    share a package folder."""
    home = DIST / "_pythons"
    env = {**os.environ, "UV_PYTHON_INSTALL_DIR": str(home)}
    uv = shutil.which("uv") or sys.exit("uv is needed to build the app's Python")
    subprocess.run([uv, "python", "install", "3.12"], env=env, check=True)
    installed = [p for p in home.iterdir() if p.is_dir() and not p.is_symlink() and not p.name.startswith(".")]
    if len(installed) != 1:
        sys.exit(f"expected one Python in {home}, found {[p.name for p in installed]}")
    python_dir = DIST / "python"
    shutil.move(str(installed[0]), python_dir)
    shutil.rmtree(home, ignore_errors=True)
    python = python_dir / ("python.exe" if WINDOWS else "bin/python")
    requirements = subprocess.run(
        [uv, "export", "--frozen", "--no-dev", "--no-hashes", "--no-emit-project", "--project", str(RUNTIME)],
        capture_output=True, text=True, check=True,
    ).stdout
    wanted = DIST / "requirements.txt"
    wanted.write_text(requirements)
    subprocess.run(
        [uv, "pip", "install", "--python", str(python), "--break-system-packages", "--no-cache", "-r", str(wanted)],
        check=True,
    )
    wanted.unlink()
    print(f"+ bundled the app's Python: {python}", flush=True)


def bundle_uv():
    """Puts `uv` in dist/uv/. The app makes notebook environments with it, and it
    fetches its own Python, so nothing has to be installed on the user's
    machine. It is a single file that needs only the system's own libraries."""
    name = "uv.exe" if WINDOWS else "uv"
    found = os.environ.get("ML_STUDIO_UV") or shutil.which("uv")
    if not found:
        sys.exit(
            "uv is needed to build the app (it is shipped with it): https://docs.astral.sh/uv/"
        )
    target = DIST / "uv"
    target.mkdir(parents=True, exist_ok=True)
    shipped = target / name
    shutil.copy2(found, shipped)  # follows a link, such as Homebrew's
    version = subprocess.run(
        [shipped, "--version"], capture_output=True, text=True, check=True
    ).stdout.strip()
    (target / "NOTICE.txt").write_text(
        f"{version}\n\nuv is made by Astral and is free software, licensed under either "
        "the MIT or the Apache-2.0 license, at your option.\nhttps://github.com/astral-sh/uv\n\n"
        "ML Studio uses it to make Python environments for notebooks. The Python it downloads\n"
        "is a python-build-standalone build (https://github.com/astral-sh/python-build-standalone,\n"
        "licensed under MPL-2.0 for the build scripts; Python itself is under the PSF license).\n"
    )
    print(f"+ bundled {version}", flush=True)


COMMANDS = {
    "setup": setup,
    "gen": gen,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
}
