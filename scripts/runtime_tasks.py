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
import tempfile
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
    `service/` the services as a native executable (a project never sees it), `runtime/` ML Studio's own source and
    scripts (the scripts run on a project's Python), and `uv/`."""
    global DIST
    if dist is not None:
        DIST = Path(dist)
    shutil.rmtree(DIST, ignore_errors=True)
    DIST.mkdir(parents=True)
    bundle_uv()
    bundle_source()
    bundle_service()


def bundle_source():
    """The runtime's own code as plain files: `scripts/` is what runs on a project's Python (training, evaluation,
    converting and loading model files), and imports `adapters/` from here. The services themselves run from the
    executable (`bundle_service`)."""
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


def bundle_service():
    """The services as a native executable: `service/mlstudio-service` and the folder of libraries beside it
    (PyInstaller, from `runtime/mlstudio_service.spec`). It needs no Python on the machine and has none of a project's
    libraries. `runtime/` (the plain source) is still shipped beside it, because a project's own Python runs some of that
    (the training, evaluation and conversion scripts) and the executable is told where it is."""
    uv = shutil.which("uv") or sys.exit("uv is needed to build the runtime")
    # The tools to build it (PyInstaller) are in the runtime's own environment.
    subprocess.run([uv, "sync", "--locked", "--python", "3.12"], cwd=RUNTIME, check=True)
    with tempfile.TemporaryDirectory(prefix="mlstudio-freeze-") as work:
        subprocess.run(
            [
                str(tool("python")), "-m", "PyInstaller", "mlstudio_service.spec", "--noconfirm", "--clean",
                "--distpath", str(DIST), "--workpath", work,
            ],
            cwd=RUNTIME, check=True,
        )  # fmt: skip
    exe = DIST / "service" / ("mlstudio-service.exe" if WINDOWS else "mlstudio-service")
    if not exe.is_file():
        sys.exit(f"the runtime's executable was not built: {exe}")
    print(f"+ built the runtime's executable: {exe}", flush=True)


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
