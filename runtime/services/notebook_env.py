"""Makes a Python environment for notebooks (docs/architecture/notebooks.md).

A kernel needs a Python with `ipykernel` and the libraries a notebook uses.
The runtime's own Python is not that: a built app carries no usable one. So
with the user's consent (the packages are downloaded) this makes a virtual
environment with `uv`, the same tool the converter uses from source.
"""

import os
import subprocess
import threading
import time
from pathlib import Path

from services import conversion
from services.log import log

TASK_TYPE = "notebook.create_env"
TIMEOUT = 30 * 60.0
BASE = ("ipykernel", "numpy", "pandas", "matplotlib", "pillow", "onnxruntime")
# What the user may add. A fixed list: a name is passed to a package installer.
OPTIONAL = (
    "torch",
    "torchvision",
    "scikit-learn",
    "scipy",
    "seaborn",
    "opencv-python-headless",
    "onnx",
)


class SetupError(Exception):
    """A failure with a message written for the user."""


def request(config: dict) -> dict:
    folder = config.get("dir")
    if not isinstance(folder, str) or not Path(folder).is_absolute():
        raise ValueError("'dir' must be an absolute path.")
    extra = config.get("packages", [])
    if not isinstance(extra, list) or any(name not in OPTIONAL for name in extra):
        raise ValueError(f"'packages' may only name: {', '.join(OPTIONAL)}.")
    return config


def python_of(folder: Path) -> Path:
    return folder / ("Scripts/python.exe" if os.name == "nt" else "bin/python")


def _run(command: list[str], task, cancelled: threading.Event, deadline: float) -> None:
    process = subprocess.Popen(
        command,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        env=conversion._environment(None),
        start_new_session=True,
    )
    last: list[str] = []

    def read() -> None:
        for line in process.stdout:
            text = line.strip()[:300]
            if text:
                last.append(text)
                del last[:-5]
                task.record("log", {"text": text})

    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    while process.poll() is None:
        if cancelled.wait(0.2):
            conversion._stop(process)
            raise InterruptedError
        if time.monotonic() > deadline:
            conversion._stop(process)
            raise SetupError("Installing took too long and was stopped.")
    reader.join(timeout=5)
    if process.returncode != 0:
        raise SetupError(f"Installing failed: {last[-1] if last else 'no output'}")


def create(config: dict, task) -> Path | None:
    """The environment's Python, or None when cancelled."""
    uv = conversion.find_uv()
    if uv is None:
        raise SetupError(
            "Creating an environment needs uv, which is not installed. "
            "Get it from https://docs.astral.sh/uv/ and try again."
        )
    folder = Path(config["dir"])
    folder.parent.mkdir(parents=True, exist_ok=True)
    python = python_of(folder)
    deadline = time.monotonic() + TIMEOUT
    packages = [*BASE, *config.get("packages", [])]
    try:
        if not python.is_file():
            task.record("log", {"text": "Creating the environment…"})
            _run(
                [uv, "venv", "--python", "3.12", str(folder)], task, task.cancel_requested, deadline
            )
        task.progress(0.2)
        task.record("log", {"text": "Installing " + ", ".join(packages)})
        _run(
            [uv, "pip", "install", "--python", str(python), *packages],
            task,
            task.cancel_requested,
            deadline,
        )
    except InterruptedError:
        return None
    if not python.is_file():
        raise SetupError("The environment was made, but it has no Python.")
    log("info", "NOTEBOOK_ENV", "notebook environment ready", task.task_id)
    return python
