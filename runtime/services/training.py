"""Trains an image classifier in a child process and hands back an ONNX model
.

The child is `scripts/train.py`, run by the project's own Python (it needs
torch, torchvision, onnx and Pillow there) inside the sandbox: no network, and it writes only in
the run's folder. This module reads the dataset, tells the child which images
to use, forwards what it reports as task events and keeps the files it makes.
"""

import json
import math
import shutil
import subprocess
import threading
import time
from pathlib import Path

from adapters import datasets
from adapters.base.errors import AdapterError
from services import conversion, requirements
from services.log import log
from services.sandbox import confine

TASK_TYPE = "train.classifier"
ARCHITECTURES = (
    "simple_cnn",
    "resnet18",
    "resnet34",
    "resnet50",
    "mobilenet_v3_small",
    "mobilenet_v3_large",
    "efficientnet_b0",
)
OPTIMIZERS = ("adamw", "adam", "sgd")
DEVICES = ("auto", "cpu", "mps", "cuda")
DEFAULT_SPLIT = ([0.8, 0.1, 0.1], 0)
TIMEOUT = 24 * 3600.0
# Files a fresh (not resumed) run must not inherit.
STALE = (
    "metrics.jsonl",
    "best.pt",
    "best.pt.part",
    "last.pt",
    "last.pt.part",
    "model.onnx",
    "samples.json",
    "train.json",
)


class TrainingError(Exception):
    """A failure with a message written for the user."""


def _number(config: dict, key: str, low: float, high: float, default, whole=False):
    value = config.get(key, default)
    right_type = int if whole else (int, float)
    if type(value) is bool or not isinstance(value, right_type) or not low <= value <= high:
        kind = "a whole number" if whole else "a number"
        raise ValueError(f"'{key}' must be {kind} from {low:g} to {high:g}.")
    return value


def request(config: dict) -> dict:
    """The checked configuration, or ValueError."""
    for key in ("dataset", "run_dir", "output_dir", "project"):
        value = config.get(key)
        if not isinstance(value, str) or not Path(value).is_absolute():
            raise ValueError(f"'{key}' must be an absolute path.")
    interpreter = config.get("python")
    if interpreter is not None and (
        not isinstance(interpreter, str) or not Path(interpreter).is_absolute()
    ):
        raise ValueError("'python' must be an absolute path.")
    weights = config.get("weights")
    if weights is not None and (not isinstance(weights, str) or not Path(weights).is_absolute()):
        raise ValueError("'weights' must be an absolute path.")
    name = config.get("name", "trained")
    if not isinstance(name, str) or not name.strip() or any(c in name for c in "/\\:\0"):
        raise ValueError("'name' must be a file name without folders.")
    if config.get("model", "resnet18") not in ARCHITECTURES:
        raise ValueError(f"'model' must be one of: {', '.join(ARCHITECTURES)}.")
    if config.get("optimizer", "adamw") not in OPTIMIZERS:
        raise ValueError(f"'optimizer' must be one of: {', '.join(OPTIMIZERS)}.")
    if config.get("device", "auto") not in DEVICES:
        raise ValueError(f"'device' must be one of: {', '.join(DEVICES)}.")
    _number(config, "epochs", 1, 1000, 10, whole=True)
    _number(config, "batch_size", 1, 1024, 32, whole=True)
    _number(config, "image_size", 16, 1024, 224, whole=True)
    _number(config, "lr", 1e-8, 10, 0.001)
    _number(config, "weight_decay", 0, 1, 0.0001)
    _number(config, "seed", 0, 2**31, 0, whole=True)
    augment = config.get("augment", {})
    if not isinstance(augment, dict):
        raise ValueError("'augment' must be an object.")
    for key, value in augment.items():
        if key not in ("flip", "color", "shift") or type(value) not in (bool, int):
            raise ValueError("'augment' takes flip, color (true or false) and shift (pixels).")
    options = config.get("dataset_options", "")
    if not isinstance(options, str):
        raise ValueError("'dataset_options' must be text.")
    try:
        datasets.parse_options(options)
    except AdapterError as error:
        raise ValueError(str(error)) from error
    return config


def _samples(config: dict, notes: list[str]) -> tuple[dict, Path, bool]:
    """The classes and the train and validation images, from the dataset."""
    options = datasets.parse_options(config.get("dataset_options", ""))
    data = datasets.open_dataset(config["dataset"], options)
    if data.task != "classification":
        raise TrainingError(
            f"This dataset is for {data.task}. Training can only use classification datasets."
        )

    def divide(rules: dict) -> dict[str, list]:
        found: dict[str, list] = {"train": [], "val": []}
        for index, sample in enumerate(data.samples):
            part = datasets.split_of(data, index, rules)
            if sample.label is None or sample.path is None or part not in found:
                continue
            found[part].append([str(sample.path), sample.label])
        return found

    found = divide(options)
    fell_back = False
    if not found["val"] or not found["train"]:
        found = divide({"split": DEFAULT_SPLIT})
        fell_back = True
        notes.append("The dataset has no train/validation split, so 80/10/10 was used.")
    if not found["train"] or not found["val"]:
        raise TrainingError("There are too few labelled images to train and validate.")
    if len(data.classes) < 2:
        raise TrainingError("The dataset needs at least two classes.")
    return {"classes": data.classes, **found}, data.root, fell_back


def _child_config(config: dict) -> dict:
    return {
        "model": config.get("model", "resnet18"),
        "weights": config.get("weights"),
        "epochs": config.get("epochs", 10),
        "batch_size": config.get("batch_size", 32),
        "image_size": config.get("image_size", 224),
        "lr": config.get("lr", 0.001),
        "weight_decay": config.get("weight_decay", 0.0001),
        "optimizer": config.get("optimizer", "adamw"),
        "device": config.get("device", "auto"),
        "seed": config.get("seed", 0),
        "augment": config.get("augment", {"flip": True}),
        "resume": bool(config.get("resume", False)),
    }


class _Forward:
    """Reads the child's output lines; keeps the last unparsed one for errors."""

    def __init__(self, task):
        self.task = task
        self.last_text = ""
        self.best: dict = {}
        self._sent, self._at = -1.0, 0.0

    def line(self, text: str) -> None:
        try:
            event = json.loads(text)
        except ValueError:
            self.last_text = text.strip()[:300] or self.last_text
            return
        if not isinstance(event, dict):
            return
        kind = event.get("event")
        if kind == "metrics":
            self.task.record("metrics", {k: v for k, v in event.items() if k != "event"})
        elif kind == "progress":
            value = event.get("value")
            now = time.monotonic()
            # One event per batch would fill the history; a few a second is plenty.
            if isinstance(value, float) and (value - self._sent >= 0.005 or now - self._at > 1):
                if math.isfinite(value):
                    self.task.progress(min(max(value, 0.0), 1.0))
                    self._sent, self._at = value, now
        elif kind == "note":
            self.task.record("log", {"text": str(event.get("text", ""))[:300]})
        elif kind == "done":
            self.best = event


def _stop(process: subprocess.Popen) -> None:
    conversion._stop(process)


def train(config: dict, task) -> Path | None:
    """The new ONNX file, or None when cancelled. Fills `task.result`."""
    notes: list[str] = []
    samples, root, fell_back = _samples(config, notes)
    run_dir = Path(config["run_dir"])
    run_dir.mkdir(parents=True, exist_ok=True)
    run_dir = run_dir.resolve()
    if not config.get("resume"):
        for name in STALE:
            (run_dir / name).unlink(missing_ok=True)
    elif not (run_dir / "last.pt").is_file():
        notes.append("There was no checkpoint to resume from, so training started again.")
        config = {**config, "resume": False}
    (run_dir / "samples.json").write_text(json.dumps(samples), encoding="utf-8")
    (run_dir / "train.json").write_text(json.dumps(_child_config(config)), encoding="utf-8")
    for note in notes:
        task.record("log", {"text": note})

    try:
        # Our script, on the project's own Python: it needs torch there.
        program, readable = conversion.project_interpreter(
            config["project"], requirements.modules(TASK_TYPE, config), python=config.get("python")
        )
    except conversion.ConversionError as error:
        raise TrainingError(str(error)) from error
    readable = [*readable, root.resolve()]
    if config.get("weights"):
        readable.append(Path(config["weights"]).resolve().parent)
    command, confined = confine(
        [*program, "train", "--config", "train.json"], run_dir, readable, services=True
    )
    if not confined:
        log("warning", "INVALID_REQUEST", "no sandbox here: training unconfined", task.task_id)

    forward = _Forward(task)
    with (run_dir / "train.log").open("wb") as errors:
        process = subprocess.Popen(
            command,
            cwd=run_dir,
            env=conversion._environment(run_dir),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=errors,
            start_new_session=True,
            text=True,
            errors="replace",
        )

        def read() -> None:
            for text in process.stdout:
                forward.line(text)

        reader = threading.Thread(target=read, daemon=True)
        reader.start()
        deadline = time.monotonic() + TIMEOUT
        while process.poll() is None:
            if task.cancel_requested.wait(0.2):
                _stop(process)
                reader.join(timeout=2)
                return None
            if time.monotonic() > deadline:
                _stop(process)
                raise TrainingError("Training took too long and was stopped.")
        reader.join(timeout=5)

    result = run_dir / "model.onnx"
    if process.returncode != 0 or result.is_symlink() or not result.is_file():
        detail = forward.last_text or _tail(run_dir / "train.log")
        raise TrainingError(f"Training failed: {detail}")
    output_dir = Path(config["output_dir"])
    output_dir.mkdir(parents=True, exist_ok=True)
    target = conversion._free_name(output_dir, config.get("name", "trained").strip())
    shutil.move(result, target)
    task.result.update(
        {
            "best_epoch": forward.best.get("best_epoch"),
            "best_val_acc": forward.best.get("best_val_acc"),
            "device": forward.best.get("device"),
            "classes": samples["classes"],
            # The app scores the same images by using this split too.
            "split_fallback": fell_back,
        }
    )
    return target


def _tail(path: Path) -> str:
    try:
        lines = path.read_text(errors="replace").strip().splitlines()
    except OSError:
        return "no output"
    return lines[-1][:300] if lines else "no output"
