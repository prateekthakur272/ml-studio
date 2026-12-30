"""Starts an evaluation on the project's own Python, so its scores come from the libraries the
project uses. Nothing of the model or the dataset is loaded in the service's process."""

import json
import math
import subprocess
import threading
import time
from collections.abc import Callable
from pathlib import Path

from adapters import evaluation
from services import conversion, requirements
from services.log import log
from services.sandbox import confine

TIMEOUT = 6 * 60 * 60
TASK_TYPE = requirements.EVALUATE
RUNTIME = Path(__file__).resolve().parents[1]


class EvaluationError(Exception):
    """The evaluation could not be run; the message is for the person."""


def request(config: dict) -> dict:
    """The checked configuration, or AdapterError/ValueError."""
    evaluation.request(config)
    project = config.get("project")
    if not isinstance(project, str) or not Path(project).is_absolute():
        raise ValueError("'project' must be an absolute path.")
    interpreter = config.get("python")
    if interpreter is not None and (
        not isinstance(interpreter, str) or not Path(interpreter).is_absolute()
    ):
        raise ValueError("'python' must be an absolute path.")
    return config


def run(config: dict, progress: Callable[[float], None], cancelled: threading.Event) -> Path | None:
    """The result file, or None when cancelled."""
    try:
        program, readable = conversion.project_interpreter(
            config["project"],
            requirements.modules(TASK_TYPE, config),
            "evaluate.py",
            python=config.get("python"),
        )
    except conversion.ConversionError as error:
        raise EvaluationError(str(error)) from error
    output = Path(config["output"])
    output.parent.mkdir(parents=True, exist_ok=True)
    work = output.parent.resolve()
    (work / "evaluate.json").write_text(json.dumps(config), encoding="utf-8")
    readable = [
        *readable,
        RUNTIME,
        Path(config["model"]).resolve().parent,
        Path(config["dataset"]).resolve(),
    ]
    command, confined = confine([*program, "evaluate.json"], work, readable, services=True)
    if not confined:
        log("warning", "INVALID_REQUEST", "no sandbox here: evaluating unconfined")

    last: dict = {}

    def read() -> None:
        for line in process.stdout:
            try:
                event = json.loads(line)
                kind = event["event"]
            except (ValueError, TypeError, KeyError):
                continue  # a library's own printing
            if kind == "progress":
                value = event.get("value")
                if isinstance(value, float) and math.isfinite(value):
                    progress(min(max(value, 0.0), 1.0))
            else:
                last.update(event)

    with (work / "evaluate.log").open("wb") as errors:
        process = subprocess.Popen(
            command,
            cwd=work,
            env=conversion._environment(work),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=errors,
            start_new_session=True,
            text=True,
            errors="replace",
        )
        reader = threading.Thread(target=read, daemon=True)
        reader.start()
        deadline = time.monotonic() + TIMEOUT
        while process.poll() is None:
            if cancelled.wait(0.2):
                conversion._stop(process)
                reader.join(timeout=2)
                return None
            if time.monotonic() > deadline:
                conversion._stop(process)
                raise EvaluationError("The evaluation took too long and was stopped.")
        reader.join(timeout=5)

    if process.returncode != 0 or last.get("event") != "done":
        raise EvaluationError(str(last.get("message") or "The evaluation failed."))
    return output
