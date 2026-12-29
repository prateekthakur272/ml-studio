#!/usr/bin/env python3
"""Runtime developer tasks (called by scripts/dev.py): setup | gen | format | lint | test | build.

`build` writes build/dist/: `uv`, ML Studio's scripts (scripts/) and its own source (services, adapters, generated,
run_service.py), which the host runs on the app's Python. No interpreter and no frozen executable is made.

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
NATIVE_BUILD = RUNTIME / "build" / "native"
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


def test_native():
    run(
        tool("cmake"), "-S", RUNTIME, "-B", NATIVE_BUILD, "-G", "Ninja",
        f"-DCMAKE_MAKE_PROGRAM={tool('ninja')}", "-DCMAKE_BUILD_TYPE=Release",
    )  # fmt: skip
    run(tool("cmake"), "--build", NATIVE_BUILD)
    run(tool("ctest"), "--test-dir", NATIVE_BUILD, "--output-on-failure")


def test():
    test_native()
    run(tool("python"), "-m", "pytest", "-q")


def build():
    """Collects what a release carries of the runtime: `uv`, ML Studio's scripts and the runtime's own source, which the
    host runs on the app's Python (and the scripts on a project's)."""
    shutil.rmtree(DIST, ignore_errors=True)
    DIST.mkdir(parents=True)
    bundle_uv()
    bundle_scripts()
    bundle_source()


def bundle_source():
    """The runtime's own code as plain files: the host starts the services from it, and the libraries named in
    runtime-requirements.txt are the ones a project's environment is given."""
    for name in ("adapters", "services", "generated"):
        shutil.copytree(
            RUNTIME / name,
            DIST / name,
            ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "tests"),
        )
    shutil.copy2(RUNTIME / "run_service.py", DIST / "run_service.py")
    import tomllib

    data = tomllib.loads((RUNTIME / "pyproject.toml").read_text())
    # llama-cpp-python needs an index of its own: the project adds it when wanted.
    wanted = [d for d in data["project"]["dependencies"] if not d.startswith("llama-cpp-python")]
    (DIST / "runtime-requirements.txt").write_text(
        "# Installed in each project's environment.\n"
        + "\n".join(wanted)
        + "\n"
    )
    print("+ bundled the runtime's source and its requirements", flush=True)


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


def bundle_scripts():
    """Our scripts for work that runs on a project's Python (training, loading
    and converting model files): plain files, next to the built runtime. The
    interpreter and the libraries they need (torch...) are the project's."""
    target = DIST / "scripts"
    shutil.rmtree(target, ignore_errors=True)
    shutil.copytree(RUNTIME / "scripts", target, ignore=shutil.ignore_patterns("__pycache__"))
    print("+ bundled scripts/", flush=True)


COMMANDS = {
    "setup": setup,
    "gen": gen,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
}
