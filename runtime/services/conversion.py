"""Turns a whole pickled PyTorch model into ONNX, when the user asks.

This is the one place where code from a model file runs: unpickling it is the
only way to rebuild the model. It happens only with the request's explicit
`allow_code_execution`, in a child process (`converter/export.py`) confined by
services/sandbox.py where the system can.

A built runtime carries the converter as an executable. From source, its
environment is made by `uv` first, before any model code runs.
"""

import math
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.pytorch_format.catalog import CACHE
from services.log import log
from services.sandbox import confine, python_roots

TASK_TYPE = "convert.pytorch_to_onnx"
TIMEOUT = 30 * 60.0
MAX_SIZE = 64 * 1024 * 1024  # elements of the example input
_SUFFIXES = {".pt", ".pth"}


class ConversionError(Exception):
    """A failure with a message written for the user."""


def request(config: dict) -> tuple[Path, Path, list[int] | None, Path]:
    """Source file, output folder, input shape and project, or ValueError."""
    if config.get("allow_code_execution") is not True:
        raise ValueError("conversion runs code from the file and needs allow_code_execution")
    paths = []
    for key in ("source", "output_dir", "project"):
        value = config.get(key)
        if not isinstance(value, str) or not Path(value).is_absolute():
            raise ValueError(f"{key} must be an absolute path")
        paths.append(Path(value))
    interpreter = config.get("python")
    if interpreter is not None and (
        not isinstance(interpreter, str) or not Path(interpreter).is_absolute()
    ):
        raise ValueError("python must be an absolute path")
    shape = config.get("input_shape")
    if shape is not None:
        positive = isinstance(shape, list) and all(type(d) is int and d > 0 for d in shape)
        if not positive or not 1 <= len(shape) <= 8 or math.prod(shape) > MAX_SIZE:
            raise ValueError("input_shape must be a short list of positive whole numbers")
    return paths[0], paths[1], shape, paths[2]


def check_convertible(source: Path) -> None:
    """Refuses anything but a whole model. Reads statically; nothing in it runs."""
    if not source.is_file():
        raise ConversionError("The file no longer exists.")
    if source.suffix.lower() not in _SUFFIXES:
        raise ConversionError("Only .pt and .pth files can be converted.")
    try:
        catalog = CACHE.get(str(source))
    except AdapterError as error:
        raise ConversionError("This file is not a model that can be converted.") from error
    details = catalog.details
    if details.get("layout") != "pickled_model":
        raise ConversionError("This file holds only weights; it can be imported as it is.")
    if details.get("risky_references"):
        # A file that also asks for os.system, eval, ... is not a model.
        raise ConversionError("This file is not a model that can be converted.")


def _uv_name() -> str:
    return "uv.exe" if os.name == "nt" else "uv"


def find_uv() -> str | None:
    """The `uv` to use: `ML_STUDIO_UV`, else one on the machine. An app started
    from the desktop has a short PATH, so look further."""
    chosen = os.environ.get("ML_STUDIO_UV")  # a developer's or tester's own
    if chosen and Path(chosen).is_file():
        return chosen
    name = _uv_name()
    places = [
        Path.home() / ".local" / "bin",
        Path.home() / ".cargo" / "bin",
        Path("/opt/homebrew/bin"),
        Path("/usr/local/bin"),
    ]
    return shutil.which("uv") or next((str(p / name) for p in places if (p / name).is_file()), None)


def _commit_files(folder: Path) -> list[Path]:
    """Ultralytics looks for a repository around itself. Inside one (a project
    kept in git) let it read which commit, and no more."""
    return [
        parent / ".git" / name
        for parent in folder.resolve().parents
        for name in ("HEAD", "config", "packed-refs", "refs")
        if (parent / ".git" / name).exists()
    ]


def scripts_dir() -> Path:
    """ML Studio's own scripts for work that needs a project's Python: next to
    the runtime's code."""
    return Path(__file__).resolve().parents[1] / "scripts"


# Package names for the modules a script imports, where they differ.
MODULE_PACKAGES = {"PIL": "pillow", "sklearn": "scikit-learn", "cv2": "opencv-python-headless"}
_FIND = (
    "import importlib.util as u, sys\n"
    "print(' '.join(m for m in sys.argv[1:] if u.find_spec(m) is None))"
)


def project_python(project: str | Path, python: str | Path | None = None) -> Path:
    """The project's own interpreter, or ConversionError saying how to get one.

    The app passes the one the project uses (`python`); without it, the environment the app
    makes in the project (`.venv`)."""
    if python:
        given = Path(python)
        if not given.is_absolute() or not given.is_file():
            raise ConversionError(f"The project's Python was not found at {python}.")
        return given
    python = Path(project) / ".venv"
    python = python / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    if not python.is_file():
        raise ConversionError(
            "This project has no Python environment yet. Create it in Python packages first."
        )
    return python


def project_interpreter(
    project: str | Path,
    needs: list[str],
    script: str = "export.py",
    python: str | Path | None = None,
) -> tuple[list[str], list[Path]]:
    """The command that runs one of our scripts on the project's interpreter,
    and the folders it has to read. The runtime owns the scripts; the project
    owns the interpreter and the libraries (torch, scikit-learn...) it imports.
    If a library is missing the error says which, and how to add it."""
    python = project_python(project, python)
    try:
        done = subprocess.run(
            [str(python), "-I", "-c", _FIND, *needs],
            capture_output=True,
            text=True,
            timeout=60,
            env=_environment(None),
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise ConversionError(f"The project's Python could not be run: {error}") from error
    if done.returncode != 0:
        raise ConversionError(
            "The project's Python could not be run. Recreate its environment in Python packages."
        )
    missing = done.stdout.split()
    if missing:
        names = sorted({MODULE_PACKAGES.get(m, m) for m in missing})
        raise ConversionError(
            f"This project's Python environment is missing {', '.join(names)}. "
            f"Add {'it' if len(names) == 1 else 'them'} in Python packages, then try again."
        )
    folder = scripts_dir()
    readable = [*python_roots(str(python)), folder.resolve(), *_commit_files(python.parent)]
    return [str(python), "-I", str(folder / script)], readable


def _environment(work: Path | None) -> dict[str, str]:
    # The child runs on the project's Python: nothing of this process's environment may steer it.
    env = {
        k: v
        for k, v in os.environ.items()
        if not k.startswith(("PYTHON", "LD_LIBRARY", "DYLD_", "VIRTUAL_ENV"))
    }
    if work is not None:
        env["YOLO_AUTOINSTALL"] = "False"
        env["YOLO_OFFLINE"] = "True"
        # Everything it writes, caches included, stays in the work folder.
        for name in ("HOME", "TMPDIR", "TEMP", "TMP", "YOLO_CONFIG_DIR", "MPLCONFIGDIR"):
            env[name] = str(work)
    return env


def _last(output: str) -> str:
    lines = output.strip().splitlines()
    return lines[-1][:300] if lines else "no output"


def _stop(process: subprocess.Popen) -> None:
    """Ends the child and everything it started."""
    if os.name == "nt":
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(process.pid)], capture_output=True)
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait()


def _free_name(folder: Path, stem: str) -> Path:
    target, number = folder / f"{stem}.onnx", 0
    while target.exists():
        number += 1
        target = folder / f"{stem}-{number}.onnx"
    return target


def convert(
    source: Path,
    output_dir: Path,
    cancelled: threading.Event,
    shape: list[int] | None = None,
    project: Path | None = None,
    python: str | None = None,
) -> Path | None:
    """The new ONNX file, or None when cancelled. The source is never changed.
    It runs on the project's interpreter, so that needs torch and onnx."""
    check_convertible(source)
    program, readable = project_interpreter(project, ["torch", "onnx"], python=python)
    arguments = ["--input", "model.pt"]
    if shape is not None:
        arguments += ["--shape", ",".join(map(str, shape))]
    with tempfile.TemporaryDirectory(prefix="mlstudio-convert-") as directory:
        work = Path(directory).resolve()
        shutil.copyfile(source, work / "model.pt")  # the exporter writes beside its input
        command, confined = confine([*program, *arguments], work, readable)
        if not confined:
            log("warning", "INVALID_REQUEST", "no sandbox here: converting unconfined")
        # Kept open, so the child cannot swap the log for a link to another file.
        with (work / "export.log").open("w+b") as log_file:
            process = subprocess.Popen(
                command,
                cwd=work,
                env=_environment(work),
                stdin=subprocess.DEVNULL,
                stdout=log_file,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
            deadline = time.monotonic() + TIMEOUT
            while process.poll() is None:
                if cancelled.wait(0.2):
                    _stop(process)
                    return None
                if time.monotonic() > deadline:
                    _stop(process)
                    raise ConversionError("The conversion took too long and was stopped.")
            log_file.seek(0)
            output = log_file.read().decode(errors="replace")
        result = work / "model.onnx"
        # A link here could point at any file of the user's.
        if process.returncode != 0 or result.is_symlink() or not result.is_file():
            raise ConversionError(f"The conversion failed: {_last(output)}")
        output_dir.mkdir(parents=True, exist_ok=True)
        target = _free_name(output_dir, source.stem)
        shutil.move(result, target)
        return target
