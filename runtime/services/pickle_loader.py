"""Loads a pickled model file in a sandbox and keeps its contents as data
.

A pickle runs code when it is loaded, which is why such files are refused
unless the user says yes. With that yes they are loaded here: in a child
process (`scripts/load_pickle.py`, on the project's Python) that can change nothing but its own
temporary folder, read nothing of the user's but a copy of the file, and use
no network. What comes back is plain data: a SafeTensors file with every array
in the object, and the settings it carried as text in that file's metadata.
The original file is never changed.
"""

import shutil
import subprocess
import tempfile
import time
from pathlib import Path

from services import conversion
from services.log import log
from services.sandbox import confine

TASK_TYPE = "load.pickled_model"
TIMEOUT = 20 * 60.0
SUFFIXES = {".pt", ".pth", ".bin", ".ckpt", ".pkl", ".pickle", ".joblib"}


class LoadError(Exception):
    """A failure with a message written for the user."""


def request(config: dict) -> tuple[Path, Path, Path]:
    """Source file, output folder and project, or ValueError for a bad request."""
    if config.get("allow_code_execution") is not True:
        raise ValueError("loading a pickled file runs code from it and needs allow_code_execution")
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
    return paths[0], paths[1], paths[2]


def _free_name(folder: Path, stem: str) -> Path:
    target, number = folder / f"{stem}.safetensors", 0
    while target.exists():
        number += 1
        target = folder / f"{stem}-{number}.safetensors"
    return target


def load(
    source: Path, output_dir: Path, cancelled, project: Path, python: str | None = None
) -> Path | None:
    """The new SafeTensors file, or None when cancelled. It runs on the
    project's interpreter: a PyTorch file needs torch there, others numpy."""
    if not source.is_file():
        raise LoadError("The file no longer exists.")
    if source.suffix.lower() not in SUFFIXES:
        raise LoadError("Only PyTorch checkpoints and pickle files can be loaded this way.")
    try:
        needs = ["torch"] if source.suffix.lower() in {".pt", ".pth", ".bin", ".ckpt"} else []
        program, readable = conversion.project_interpreter(
            project, ["numpy", *needs], "export.py", python=python
        )
    except conversion.ConversionError as error:
        raise LoadError(str(error)) from error
    with tempfile.TemporaryDirectory(prefix="mlstudio-load-") as directory:
        work = Path(directory).resolve()
        # The child reads a copy, so it needs no access to where the file is.
        copied = work / ("input" + source.suffix.lower())
        shutil.copyfile(source, copied)
        command, confined = confine(
            [*program, "load", "--input", copied.name, "--name", source.name], work, readable
        )
        if not confined:
            log("warning", "INVALID_REQUEST", "no sandbox here: loading unconfined")
        with (work / "load.log").open("w+b") as log_file:
            process = subprocess.Popen(
                command,
                cwd=work,
                env=conversion._environment(work),
                stdin=subprocess.DEVNULL,
                stdout=log_file,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
            deadline = time.monotonic() + TIMEOUT
            while process.poll() is None:
                if cancelled.wait(0.2):
                    conversion._stop(process)
                    return None
                if time.monotonic() > deadline:
                    conversion._stop(process)
                    raise LoadError("Loading took too long and was stopped.")
            log_file.seek(0)
            output = log_file.read().decode(errors="replace")
        result = work / "model.safetensors"
        # A link here could point at any file of the user's.
        if process.returncode != 0 or result.is_symlink() or not result.is_file():
            raise LoadError(f"The file could not be loaded: {_reason(output)}")
        output_dir.mkdir(parents=True, exist_ok=True)
        target = _free_name(output_dir, source.stem)
        shutil.move(result, target)
        return target


def _reason(output: str) -> str:
    lines = [line for line in output.strip().splitlines() if line.strip()]
    text = lines[-1] if lines else "no output"
    # A refused action inside the sandbox is the sandbox working: say so.
    if "Operation not permitted" in text or "PermissionError" in text:
        return (
            "the file tried to do something the sandbox does not allow "
            f"(change files, or reach the network): {text[:200]}"
        )
    return text[:300]
