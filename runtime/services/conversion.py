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
import re
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.pytorch_format.catalog import CACHE
from services import requirements
from services.log import log
from services.sandbox import confine, python_roots

TASK_TYPE = "convert.pytorch_to_onnx"
WEIGHTS_TASK_TYPE = "convert.weights_to_onnx"
TIMEOUT = 30 * 60.0
MAX_SIZE = 64 * 1024 * 1024  # elements of the example input
_SUFFIXES = {".pt", ".pth"}


# Said where a file's own code would have to run and nothing can confine it.
NO_SANDBOX = (
    "This system has no sandbox, and loading this file would run code from it, "
    "so it was not loaded."
)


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


MODULE_PACKAGES = requirements.MODULE_PACKAGES
_FIND = (
    "import importlib.util as u, sys\n"
    "print(' '.join(m for m in sys.argv[1:] if u.find_spec(m) is None))"
)


def project_python(python: str | Path | None) -> Path:
    """The project's own interpreter, as the app names it, or ConversionError saying what is wrong.

    The runtime keeps no idea of where a project's environment is: the app passes the interpreter in
    the task's configuration (`python`)."""
    if not python:
        raise ConversionError(
            "No Python was given for this project. The app chooses it and passes it with the task."
        )
    given = Path(python)
    if not given.is_absolute() or not given.is_file():
        raise ConversionError(f"The project's Python was not found at {python}.")
    return given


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
    python = project_python(python)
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
    return [str(python), "-I", "-B", str(folder / script)], readable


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
    return _plain(lines[-1])[:600] if lines else "no output"


def _plain(text: str) -> str:
    """Without the colour codes a program writes for a terminal."""
    return re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "", text)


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
    program, readable = project_interpreter(
        project, requirements.modules(TASK_TYPE, {}), python=python
    )
    arguments = ["--input", "model.pt"]
    if shape is not None:
        arguments += ["--shape", ",".join(map(str, shape))]
    return _export(
        program, readable, arguments, source, "model.pt", output_dir, cancelled, runs_code=True
    )


ARCHITECTURES = (
    "simple_cnn",
    "resnet18",
    "resnet34",
    "resnet50",
    "mobilenet_v3_small",
    "mobilenet_v3_large",
    "efficientnet_b0",
)
_WEIGHT_SUFFIXES = {".pt", ".pth", ".bin", ".safetensors"}


def request_weights(config: dict) -> dict:
    """What making weights runnable is asked for, checked; ValueError otherwise. Nothing in the
    file runs (only its
    tensors are read), so unlike a whole model this needs no consent."""
    values: dict = {}
    for key in ("source", "output_dir", "project"):
        value = config.get(key)
        if not isinstance(value, str) or not Path(value).is_absolute():
            raise ValueError(f"{key} must be an absolute path")
        values[key] = Path(value)
    if values["source"].suffix.lower() not in _WEIGHT_SUFFIXES:
        raise ValueError("weights are a .pt, .pth, .bin or .safetensors file")
    interpreter = config.get("python")
    if interpreter is not None and (
        not isinstance(interpreter, str) or not Path(interpreter).is_absolute()
    ):
        raise ValueError("python must be an absolute path")
    values["python"] = interpreter
    architecture = config.get("architecture")
    if architecture not in (None, "auto") and architecture not in ARCHITECTURES:
        raise ValueError(f"architecture must be one of {', '.join(ARCHITECTURES)}, or auto")
    values["architecture"] = None if architecture in (None, "auto") else architecture
    classes = config.get("classes")
    if classes is not None and not (type(classes) is int and 1 <= classes <= 100_000):
        raise ValueError("classes must be a whole number from 1 to 100000")
    values["classes"] = classes
    names = config.get("class_names")
    if names is not None:
        if (
            not isinstance(names, list)
            or not names
            or len(names) > 100_000
            or not all(isinstance(n, str) and n and "," not in n and "\n" not in n for n in names)
        ):
            raise ValueError("class_names is a list of names without commas")
    values["class_names"] = names
    size = config.get("image_size", 224)
    if not (type(size) is int and 16 <= size <= 4096):
        raise ValueError("image_size must be a whole number from 16 to 4096")
    values["image_size"] = size
    return values


def convert_weights(values: dict, cancelled: threading.Event) -> Path | None:
    """A runnable ONNX model made from a weights file, or None when cancelled. The architecture is
    the one asked
    for, or the first this app can build that the weights fit exactly."""
    source: Path = values["source"]
    if not source.is_file():
        raise ConversionError("The weights file was not found.")
    needs = requirements.modules(
        WEIGHTS_TASK_TYPE, {"source": str(source), "architecture": values["architecture"]}
    )
    program, readable = project_interpreter(values["project"], needs, python=values["python"])
    copy_as = "weights" + source.suffix.lower()
    arguments = ["weights", "--input", copy_as, "--size", str(values["image_size"])]
    if values["architecture"]:
        arguments += ["--arch", values["architecture"]]
    if values["classes"]:
        arguments += ["--classes", str(values["classes"])]
    if values["class_names"]:
        arguments += ["--names", ",".join(values["class_names"])]
    return _export(program, readable, arguments, source, copy_as, values["output_dir"], cancelled)


def _export(
    program: list[str],
    readable: list[Path],
    arguments: list[str],
    source: Path,
    copy_as: str,
    output_dir: Path,
    cancelled: threading.Event,
    runs_code: bool = False,
) -> Path | None:
    with tempfile.TemporaryDirectory(prefix="mlstudio-convert-") as directory:
        work = Path(directory).resolve()
        shutil.copyfile(source, work / copy_as)  # the exporter writes beside its input
        command, confined = confine([*program, *arguments], work, readable)
        if not confined:
            if runs_code:
                raise ConversionError(NO_SANDBOX)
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
