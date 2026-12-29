"""Running `uv` for a project's environment (docs/architecture/packages.md).

The tool that makes a project's Python environment and installs its packages
is `uv`: the one shipped with the app, with a Python of its own that it
downloads into a folder of the app's. This holds what running it needs: its
settings, the process with progress and cancelling, and the reason it failed.
Nothing on the machine needs to be installed, and nothing on it is touched.
"""

import subprocess
import threading
import time

from services import conversion

TIMEOUT = 30 * 60.0
PYTHON_VERSION = "3.12"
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


def uv_environment(python_dir: str | None) -> dict[str, str]:
    """uv's settings for this job. It uses only Pythons it manages itself, kept
    where the app says, and ignores configuration files of the user's."""
    env = conversion._environment(None)
    env["UV_PYTHON_PREFERENCE"] = "only-managed"
    env["UV_PYTHON_DOWNLOADS"] = "automatic"
    env["UV_NO_CONFIG"] = "1"
    if python_dir:
        env["UV_PYTHON_INSTALL_DIR"] = python_dir
    return env


def explain(lines: list[str]) -> str:
    """The sentence in uv's output that says why it failed. uv ends with advice
    that makes no sense alone ("provide the --frozen flag"), so the reason is
    looked for first: a resolver's "Because ..." paragraph, or an `error:` line."""
    text = [line.lstrip("╰─▶× ").strip() for line in lines]
    for number, line in enumerate(text):
        if line.startswith("Because") or line.startswith("No solution found"):
            paragraph = []
            for follow in text[number : number + 6]:
                if not follow or follow.startswith(("hint:", "help:")):
                    break
                paragraph.append(follow)
            return " ".join(paragraph)[:400]
    for line in text:
        if line.lower().startswith("error:"):
            return line[len("error:") :].strip()[:400]
    return (lines[-1] if lines else "no output")[:300]


def run_uv(
    command: list[str],
    task,
    cancelled: threading.Event,
    deadline: float,
    env: dict[str, str],
) -> None:
    process = subprocess.Popen(
        command,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        env=env,
        start_new_session=True,
    )
    last: list[str] = []

    def read() -> None:
        for line in process.stdout:
            text = line.strip()[:300]
            if text:
                last.append(text)
                del last[:-40]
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
        raise SetupError(f"Installing failed: {explain(last)}")
