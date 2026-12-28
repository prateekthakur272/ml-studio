#!/usr/bin/env python3
"""Runtime developer tasks: setup | gen | format | lint | test | build.

`build` writes build/dist/: the manifest, the converter (leave it out with
`build --without-converter`) and one executable, with its
libraries beside it, that needs no installed Python.

This component needs only this folder and ../contracts. It never reads the UI.
"""

import platform
import shutil
import subprocess
import sys
from pathlib import Path

RUNTIME = Path(__file__).resolve().parent
CONTRACTS = RUNTIME.parent / "contracts"
WINDOWS = platform.system() == "Windows"
VENV_BIN = RUNTIME / ".venv" / ("Scripts" if WINDOWS else "bin")
NATIVE_BUILD = RUNTIME / "build" / "native"
DIST = RUNTIME / "build" / "dist"
# Packages whose version is read at run time, so their metadata must be frozen too.
METADATA = (
    "ai-edge-litert",
    "grpcio",
    "h5py",
    "jupyter-client",
    "llama-cpp-python",
    "numpy",
    "onnx",
    "onnxruntime",
    "opencv-python-headless",
    "pillow",
    "protobuf",
    "pycocotools",
    "pyyaml",
    "tokenizers",
)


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


def build(with_converter=True):
    """Freezes the runtime. Build on each operating system for that system."""
    shutil.rmtree(DIST, ignore_errors=True)
    work = RUNTIME / "build" / "pyinstaller"
    # Adapters and services are imported by name, so PyInstaller cannot see them.
    options = ["--paths", RUNTIME, "--paths", RUNTIME / "generated"]
    for package in ("adapters", "services", "mlstudio", "ai_edge_litert", "h5py"):
        options += ["--collect-submodules", package]
    options += ["--collect-all", "llama_cpp"]  # its native libraries
    # Notebook kernels: found through entry points and loaded by name.
    for package in ("jupyter_client", "jupyter_core", "traitlets"):
        options += ["--collect-submodules", package]
    options += ["--collect-all", "zmq"]
    for distribution in METADATA:
        options += ["--copy-metadata", distribution]
    run(
        tool("python"), "-m", "PyInstaller", "--noconfirm", "--clean", "--onedir",
        "--name", "mlstudio-service", "--distpath", work / "dist",
        "--workpath", work, "--specpath", work, *options, RUNTIME / "run_service.py",
    )  # fmt: skip
    # One folder, not one file: a single file unpacks itself on every start, which
    # takes seconds and outlasts the binder's and the app's patience.
    DIST.mkdir(parents=True)
    shutil.move(work / "dist" / "mlstudio-service", DIST / "bin")
    # The same manifest serves both: here bin/mlstudio-service is the executable.
    shutil.copy2(RUNTIME / "services.toml", DIST / "services.toml")
    if with_converter:
        build_converter()


def build_converter():
    """PyTorch and Ultralytics (AGPL-3.0) as their own executable, in dist/converter/."""
    project = RUNTIME / "converter"
    work = RUNTIME / "build" / "pyinstaller-converter"
    run("uv", "sync", "--locked", "--project", project, "--python", "3.12")
    options = []
    for package in ("ultralytics", "onnxslim", "torchvision"):
        options += ["--collect-all", package]
    for distribution in ("torch", "torchvision", "ultralytics", "onnx", "onnxslim", "numpy"):
        options += ["--copy-metadata", distribution]
    run(
        "uv", "run", "--project", project, "--locked", "python", "-m", "PyInstaller",
        "--noconfirm", "--clean", "--onedir", "--name", "mlstudio-converter",
        "--distpath", work / "dist", "--workpath", work, "--specpath", work,
        *options, project / "export.py",
    )  # fmt: skip
    shutil.move(work / "dist" / "mlstudio-converter", DIST / "converter")
    program = DIST / "converter" / ("mlstudio-converter" + (".exe" if WINDOWS else ""))
    run(program, "--self-check")


COMMANDS = {
    "setup": setup,
    "gen": gen,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
}

if __name__ == "__main__":
    if sys.argv[1:] == ["build", "--without-converter"]:
        build(with_converter=False)
        sys.exit()
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        COMMANDS[sys.argv[1]]()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
