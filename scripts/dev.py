#!/usr/bin/env python3
"""Developer tasks for every OS: setup | gen | format | lint | test | build."""

import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "runtime"
WINDOWS = platform.system() == "Windows"
VENV_BIN = RUNTIME / ".venv" / ("Scripts" if WINDOWS else "bin")
DART_PACKAGES = [ROOT / "packages" / "domain", ROOT / "packages" / "ipc_client"]
APP = ROOT / "apps" / "desktop"
GRAPH_VIEW = ROOT / "packages" / "graph_view"
NATIVE_BUILD = ROOT / "build" / "native"


def run(*command, cwd=ROOT):
    executable = shutil.which(str(command[0])) or str(command[0])
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run([executable, *map(str, command[1:])], cwd=cwd, check=True)


def tool(name):
    return VENV_BIN / (name + (".exe" if WINDOWS else ""))


def setup():
    run("uv", "sync", "--project", RUNTIME, "--locked", "--python", "3.12")
    run("flutter", "pub", "get")


def gen():
    """Regenerates the Dart and Python protobuf/gRPC bindings."""
    import json
    from urllib.parse import unquote, urlparse
    from urllib.request import url2pathname

    config_path = ROOT / ".dart_tool" / "package_config.json"
    packages = json.loads(config_path.read_text())["packages"]
    root_uri = next(p["rootUri"] for p in packages if p["name"] == "protoc_plugin")
    parsed = urlparse(root_uri)
    plugin_root = (
        Path(url2pathname(unquote(parsed.path)))
        if parsed.scheme == "file"
        else (config_path.parent / unquote(root_uri)).resolve()
    )
    plugin = ROOT / "build" / ("protoc-gen-dart" + (".exe" if WINDOWS else ""))
    plugin.parent.mkdir(exist_ok=True)
    run(
        "dart", "compile", "exe", f"--packages={config_path}",
        plugin_root / "bin" / "protoc_plugin.dart", "-o", plugin,
    )  # fmt: skip

    dart_out = ROOT / "packages" / "ipc_client" / "lib" / "src" / "generated"
    python_out = RUNTIME / "worker" / "generated"
    for directory in (dart_out, python_out):
        shutil.rmtree(directory, ignore_errors=True)
        directory.mkdir(parents=True)
    run(
        tool("python"), "-m", "grpc_tools.protoc", "-Iproto",
        f"--plugin=protoc-gen-dart={plugin}",
        f"--dart_out=grpc:{dart_out}",
        f"--python_out={python_out}",
        f"--grpc_python_out={python_out}",
        "mlstudio/runtime/v1/runtime.proto",
    )  # fmt: skip
    run("dart", "format", dart_out)


def dart_sources():
    dirs = [APP / "lib", APP / "test"]
    dirs += [p / sub for p in [*DART_PACKAGES, GRAPH_VIEW] for sub in ("lib", "test")]
    return sorted(
        f for d in dirs for f in d.rglob("*.dart") if "generated" not in f.parts
    )


def format_code(check=False):
    flags = ["--output=none", "--set-exit-if-changed"] if check else []
    run("dart", "format", *flags, *dart_sources())
    run(
        tool("ruff"),
        "format",
        *(["--check"] if check else []),
        RUNTIME,
        ROOT / "scripts",
    )


def lint():
    format_code(check=True)
    run("flutter", "analyze")
    run(tool("ruff"), "check", RUNTIME, ROOT / "scripts")


def test_native():
    run(
        tool("cmake"), "-S", ROOT, "-B", NATIVE_BUILD, "-G", "Ninja",
        f"-DCMAKE_MAKE_PROGRAM={tool('ninja')}", "-DCMAKE_BUILD_TYPE=Release",
    )  # fmt: skip
    run(tool("cmake"), "--build", NATIVE_BUILD)
    run(tool("ctest"), "--test-dir", NATIVE_BUILD, "--output-on-failure")


def test():
    test_native()
    run(tool("python"), "-m", "pytest", "-q", cwd=RUNTIME)
    for package in DART_PACKAGES:
        run("dart", "test", cwd=package)
    run("flutter", "test", cwd=GRAPH_VIEW)
    run("flutter", "test", cwd=APP)


def build():
    target = {"Darwin": "macos", "Windows": "windows", "Linux": "linux"}[
        platform.system()
    ]
    run("flutter", "build", target, "--debug", cwd=APP)


COMMANDS = {
    "setup": setup,
    "gen": gen,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        COMMANDS[sys.argv[1]]()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
