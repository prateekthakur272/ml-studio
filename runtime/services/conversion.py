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
from adapters.pytorch_format.pickle_reader import FULL_MODEL_MESSAGE
from services.log import log
from services.sandbox import confine

TASK_TYPE = "convert.pytorch_to_onnx"
TIMEOUT = 30 * 60.0  # from source, the first run downloads PyTorch
CONVERTER = Path(__file__).resolve().parents[1] / "converter"
MAX_SIZE = 64 * 1024 * 1024  # elements of the example input
_SUFFIXES = {".pt", ".pth"}


class ConversionError(Exception):
    """A failure with a message written for the user."""


def request(config: dict) -> tuple[Path, Path, list[int] | None]:
    """Source file, output folder and input shape, or ValueError for a bad request."""
    if config.get("allow_code_execution") is not True:
        raise ValueError("conversion runs code from the file and needs allow_code_execution")
    paths = []
    for key in ("source", "output_dir"):
        value = config.get(key)
        if not isinstance(value, str) or not Path(value).is_absolute():
            raise ValueError(f"{key} must be an absolute path")
        paths.append(Path(value))
    shape = config.get("input_shape")
    if shape is not None:
        positive = isinstance(shape, list) and all(type(d) is int and d > 0 for d in shape)
        if not positive or not 1 <= len(shape) <= 8 or math.prod(shape) > MAX_SIZE:
            raise ValueError("input_shape must be a short list of positive whole numbers")
    return paths[0], paths[1], shape


def check_convertible(source: Path) -> None:
    """Refuses anything but a whole model. Reads statically; nothing in it runs."""
    if not source.is_file():
        raise ConversionError("The file no longer exists.")
    if source.suffix.lower() not in _SUFFIXES:
        raise ConversionError("Only .pt and .pth files can be converted.")
    try:
        CACHE.get(str(source))
    except AdapterError as error:
        # A file that asks for something else (os.system, ...) is not a model.
        refused = error.code == "UNSAFE_FORMAT_REQUIRES_CONSENT"
        if refused and str(error).startswith(FULL_MODEL_MESSAGE):
            return
        raise ConversionError("This file is not a model that can be converted.") from error
    raise ConversionError("This file holds only weights; it can be imported as it is.")


def find_uv() -> str | None:
    """An app started from the desktop has a short PATH, so look further."""
    name = "uv.exe" if os.name == "nt" else "uv"
    places = [
        Path.home() / ".local" / "bin",
        Path.home() / ".cargo" / "bin",
        Path("/opt/homebrew/bin"),
        Path("/usr/local/bin"),
    ]
    return shutil.which("uv") or next((str(p / name) for p in places if (p / name).is_file()), None)


def _prepare_source() -> tuple[list[str], list[Path]]:
    """The converter's environment, made with uv. Downloads packages only."""
    venv = CONVERTER / ".venv"
    python = venv / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    uv = find_uv()
    if uv is not None:
        done = subprocess.run(
            [uv, "sync", "--locked", "--project", str(CONVERTER), "--python", "3.12"],
            capture_output=True,
            text=True,
            env=_environment(None),
            timeout=TIMEOUT,
        )
        if done.returncode:
            raise ConversionError(f"The converter could not be installed: {_last(done.stderr)}")
    elif not python.is_file():
        raise ConversionError(
            "Conversion needs uv, which is not installed. Get it from "
            "https://docs.astral.sh/uv/ and try again."
        )
    # A virtual environment borrows the standard library of the Python that made it.
    home = python.resolve().parents[1]
    program = [str(python), "-I", str(CONVERTER / "export.py")]
    return program, [CONVERTER.resolve(), home, *_commit_files(CONVERTER)]


def _commit_files(folder: Path) -> list[Path]:
    """Ultralytics looks for a repository around itself. Inside one (a source
    run, or a build in the source tree) let it read which commit, and no more."""
    return [
        parent / ".git" / name
        for parent in folder.resolve().parents
        for name in ("HEAD", "config", "packed-refs", "refs")
        if (parent / ".git" / name).exists()
    ]


def converter() -> tuple[list[str], list[Path]]:
    """The command that exports, and the folders it has to read."""
    if not getattr(sys, "frozen", False):
        return _prepare_source()
    # dist/bin/mlstudio-service -> dist/converter/
    folder = Path(sys.executable).resolve().parents[1] / "converter"
    program = folder / ("mlstudio-converter.exe" if os.name == "nt" else "mlstudio-converter")
    if not program.is_file():
        raise ConversionError("This build of ML Studio was made without the converter.")
    return [str(program)], [folder, *_commit_files(folder)]


def _environment(work: Path | None) -> dict[str, str]:
    # A frozen runtime points the loader at its own libraries; the child must not.
    env = {
        k: v
        for k, v in os.environ.items()
        if not k.startswith(("PYTHON", "_PYI", "LD_LIBRARY", "DYLD_", "VIRTUAL_ENV"))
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
) -> Path | None:
    """The new ONNX file, or None when cancelled. The source is never changed."""
    check_convertible(source)
    program, readable = converter()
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
