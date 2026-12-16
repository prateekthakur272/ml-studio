#!/usr/bin/env python3
"""UI developer tasks: setup | gen | format | lint | test | build | release.

`release` needs the binder and runtime in bundle/ (scripts/dev.py package).

This component needs only desktop/ and contracts/. It never reads the
runtime.
"""

import json
import platform
import shutil
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse
from urllib.request import url2pathname

UI = Path(__file__).resolve().parents[1]
CONTRACTS = UI.parent / "contracts"
DOMAIN = UI / "packages" / "domain"
IPC = UI / "packages" / "ipc_client"
GRAPH_VIEW = UI / "packages" / "graph_view"
WINDOWS = platform.system() == "Windows"
# Pinned tools, fetched by uv; the UI has no Python environment of its own.
PROTOC = "grpcio-tools==1.86.0"
RUFF = "ruff==0.17.7"


def run(*command, cwd=UI):
    executable = shutil.which(str(command[0])) or str(command[0])
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run([executable, *map(str, command[1:])], cwd=cwd, check=True)


def setup():
    run("flutter", "pub", "get")


def gen():
    """Regenerates the Dart bindings from ../contracts/proto."""
    config_path = UI / ".dart_tool" / "package_config.json"
    packages = json.loads(config_path.read_text())["packages"]
    root_uri = next(p["rootUri"] for p in packages if p["name"] == "protoc_plugin")
    parsed = urlparse(root_uri)
    plugin_root = (
        Path(url2pathname(unquote(parsed.path)))
        if parsed.scheme == "file"
        else (config_path.parent / unquote(root_uri)).resolve()
    )
    plugin = UI / "build" / ("protoc-gen-dart" + (".exe" if WINDOWS else ""))
    plugin.parent.mkdir(exist_ok=True)
    run(
        "dart", "compile", "exe", f"--packages={config_path}",
        plugin_root / "bin" / "protoc_plugin.dart", "-o", plugin,
    )  # fmt: skip

    out = IPC / "lib" / "src" / "generated"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    proto = CONTRACTS / "proto"
    run(
        "uv", "run", "--no-project", "--python", "3.12", "--with", PROTOC,
        "python", "-m", "grpc_tools.protoc", f"-I{proto}",
        f"--plugin=protoc-gen-dart={plugin}", f"--dart_out=grpc:{out}",
        *sorted(p.relative_to(proto).as_posix() for p in proto.rglob("*.proto")),
    )  # fmt: skip
    run("dart", "format", out)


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


def release():
    build("--release")


COMMANDS = {
    "setup": setup,
    "gen": gen,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
    "release": release,
}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        COMMANDS[sys.argv[1]]()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
