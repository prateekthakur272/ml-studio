"""Runs an ONNX model over a dataset and scores it
."""

import json
import math
import os
import tempfile
import time
from pathlib import Path

import numpy as np

from adapters import datasets
from adapters.base.errors import AdapterError
from adapters.evaluation import classification, detection
from adapters.onnx_runtime import detection as boxes_of
from adapters.onnx_runtime import fills, image, outputs, runner, signature
from adapters.onnx_runtime.common import parse_options
from adapters.onnx_runtime.sessions import CACHE

SCHEMA_VERSION = "1.0"
MAX_SAMPLES = 50_000
MIN_CONFIDENCE = 0.001  # average precision needs the unlikely boxes too
MAX_SHOWN_BOXES = 50
MAX_SCATTER = 2000
MAX_CANDIDATES = 300  # boxes kept per image for average precision
SYSTEMATIC = 5  # this many failures before any success means the setup is wrong
MAX_FAILED_SHARE = 0.5


def invalid(message: str) -> AdapterError:
    return AdapterError("INVALID_REQUEST", message)


def request(config: dict) -> dict:
    """The checked configuration, or AdapterError."""
    for key in ("model", "dataset", "output"):
        value = config.get(key)
        if not isinstance(value, str) or not Path(value).is_absolute():
            raise invalid(f"'{key}' must be an absolute path.")
    if not config["output"].endswith(".json"):
        raise invalid("'output' must be a .json file.")
    mapping = config.get("mapping")
    if mapping is not None and not (
        isinstance(mapping, list) and all(m is None or type(m) is int for m in mapping)
    ):
        raise invalid("'mapping' must list a dataset class or null for each model class.")
    for key, default in (("confidence", 0.25), ("overlap", 0.45)):
        value = config.get(key, default)
        if type(value) not in (int, float) or not 0 <= value <= 1:
            raise invalid(f"'{key}' must be a number from 0 to 1.")
    return config


def _chosen(data, config: dict, options: dict) -> list[int]:
    split = config.get("split", "")
    return [
        i
        for i in range(len(data.samples))
        if not split or datasets.split_of(data, i, options) == split
    ]


def _mapping(config, data, model_names) -> list | None:
    """Dataset class per model class: as given, else by name, else by position."""
    given = config.get("mapping")
    if given is not None:
        if any(m is not None and not 0 <= m < len(data.classes) for m in given):
            raise invalid("'mapping' names a class the dataset does not have.")
        return given
    if not model_names:
        return None
    lookup = {name.strip().lower(): i for i, name in enumerate(data.classes)}
    found = [lookup.get(name.strip().lower()) for name in model_names]
    if all(m is None for m in found):
        raise invalid("None of the model's class names are in the dataset. Map them by hand.")
    return found


class _Model:
    def __init__(self, path: str, options: dict):
        self.loaded = CACHE.get(path, "")
        self.declared = boxes_of.declared(self.loaded.session)
        self.options = boxes_of.fixed_options(options) if self.declared.fixed_input else options
        if self.declared.normalises:
            self.options = boxes_of.own_normalisation(self.options)
        self.inputs = self.loaded.inputs()
        found = signature.find_labels_file(Path(path).parent)
        self.names = (
            (found[1] if found else None)
            or self.declared.names
            or signature.config_labels(Path(path).parent)
        )

    def run(self, picture):
        """`(named outputs, plan)` for one decoded image."""
        plan, tensor = image.preprocess(picture, self.options, self.inputs)
        feed = fills.build_feed(
            self.inputs,
            self.options.get("other_inputs") or {},
            {plan.input["name"]: tensor},
            strict=True,
            skip_validation=frozenset({plan.input["name"]}),
        )
        return runner.execute(self.loaded.session, feed), plan


def _read(sample):
    data = sample.path.read_bytes() if sample.path else b""
    return image.decode(data)


def _probabilities(results) -> np.ndarray:
    for _, value in results:
        if isinstance(value, np.ndarray) and value.dtype.kind == "f":
            flat = value.reshape(-1).astype(np.float64)
            if flat.size >= 2 and np.isfinite(flat).all():
                if not (flat.min() >= 0 and flat.max() <= 1 and abs(flat.sum() - 1) < 1e-3):
                    flat = outputs._softmax(flat)
                return flat
    raise invalid("The model's output is not a list of class scores.")


class _Classification:
    def __init__(self, config, data, model):
        self.data, self.model = data, model
        self.mapping = _mapping(config, data, model.names)
        self.truth, self.rows, self.samples = [], [], []

    def add(self, index, sample, picture):
        if sample.label is None:
            return False
        results, _ = self.model.run(picture)
        given = _probabilities(results)
        mapping = self.mapping or list(range(len(self.data.classes)))
        if len(mapping) != len(given):
            raise invalid(
                f"The model scores {len(given)} classes and the dataset has "
                f"{len(self.data.classes)}. Add the model's class names (labels.txt) or map them."
            )
        row = np.zeros(len(self.data.classes), dtype=np.float32)
        for source, target in enumerate(mapping):
            if target is not None:
                row[target] += given[source]
        predicted = int(row.argmax())
        self.truth.append(sample.label)
        self.rows.append(row)
        self.samples.append(
            {
                "id": index,
                "truth": self.data.classes[sample.label],
                "predicted": self.data.classes[predicted],
                "confidence": round(float(row[predicted]), 5),
                "correct": predicted == sample.label,
            }
        )
        return True

    def finish(self):
        found = classification.scores(np.array(self.truth), np.stack(self.rows), self.data.classes)
        # The most confident mistakes first, then the least confident successes.
        self.samples.sort(
            key=lambda s: (s["correct"], -s["confidence"] if not s["correct"] else s["confidence"])
        )
        return {**found, "samples": self.samples}


class _Detection:
    def __init__(self, config, data, model):
        self.data, self.model = data, model
        self.mapping = _mapping(config, data, model.names)
        self.confidence = float(config.get("confidence", 0.25))
        block = dict(model.options.get("detection") or {})
        block.update(confidence=MIN_CONFIDENCE, overlap=float(config.get("overlap", 0.45)))
        self.how = boxes_of.settings({"task": "detection", "detection": block})
        self.images, self.samples = [], []

    def add(self, index, sample, picture):
        width, height = picture.size
        sample.size = (width, height)
        results, plan = self.model.run(picture)
        found = boxes_of.decode(
            results, self.how, self.model.declared, self.model.names,
            picture.size, (plan.width, plan.height), plan.resize,
        )  # fmt: skip
        if found is None:
            raise invalid("The model's outputs could not be read as boxes.")
        predicted = []
        strongest = sorted(found["boxes"], key=lambda b: -b["score"])[:MAX_CANDIDATES]
        for box in strongest:
            label = box["index"]
            if self.mapping is not None:
                label = self.mapping[label] if label < len(self.mapping) else None
            if label is None or label >= len(self.data.classes):
                continue
            x1, y1, x2, y2 = box["box"]
            predicted.append(
                (label, box["score"], x1 * width, y1 * height, x2 * width, y2 * height)
            )
        truth = []
        for box in sample.boxes:
            placed = datasets._fractions(sample, box)
            if placed:
                x, y, w, h = placed
                truth.append(
                    (box[0], 1.0, x * width, y * height, (x + w) * width, (y + h) * height)
                )
        self.images.append((truth, predicted))
        shown = [p for p in predicted if p[1] >= self.confidence]
        right = sum(taken is not None for _, taken in detection.match(truth, shown))
        self.samples.append(
            {
                "id": index,
                "correct_boxes": right,
                "false_boxes": len(shown) - right,
                "missed_boxes": len(truth) - right,
                "predicted": [
                    {
                        "index": label,
                        "label": self.data.classes[label],
                        "score": round(score, 4),
                        "box": [
                            round(x1 / width, 5), round(y1 / height, 5),
                            round(x2 / width, 5), round(y2 / height, 5),
                        ],
                    }
                    for label, score, x1, y1, x2, y2 in shown[:MAX_SHOWN_BOXES]
                ],
            }
        )  # fmt: skip
        return True

    def finish(self):
        found = detection.scores(self.images, self.data.classes, self.confidence)
        self.samples.sort(key=lambda s: -(s["false_boxes"] + s["missed_boxes"]))
        return {**found, "samples": self.samples}


class _Regression:
    def __init__(self, config, data, model):
        self.model = model
        self.pairs, self.samples = [], []

    def add(self, index, sample, picture):
        if sample.value is None:
            return False
        results, _ = self.model.run(picture)
        value = next((v for _, v in results if isinstance(v, np.ndarray) and v.size == 1), None)
        if value is None or not math.isfinite(float(value.reshape(-1)[0])):
            raise invalid("The model does not give a single number.")
        predicted = float(value.reshape(-1)[0])
        self.pairs.append((sample.value, predicted))
        self.samples.append({"id": index, "truth": sample.value, "predicted": predicted})
        return True

    def finish(self):
        truth, predicted = np.array(self.pairs).T
        error = predicted - truth
        spread = float(((truth - truth.mean()) ** 2).sum())
        step = max(1, len(truth) // MAX_SCATTER)
        self.samples.sort(key=lambda s: -abs(s["predicted"] - s["truth"]))
        mse = float((error**2).mean())
        return {
            "metrics": {
                "mae": round(float(np.abs(error).mean()), 6),
                "mse": round(mse, 6),
                "rmse": round(math.sqrt(mse), 6),
                "r2": round(1 - float((error**2).sum()) / spread, 6) if spread else None,
            },
            "scatter": [[float(t), float(p)] for t, p in zip(truth, predicted, strict=True)][
                ::step
            ],
            "residuals": datasets._histogram(error.tolist(), 20),
            "samples": self.samples,
        }


_SCORERS = {
    "classification": _Classification,
    "detection": _Detection,
    "regression": _Regression,
}


def evaluate(config: dict, progress=lambda value: None, cancelled=lambda: False) -> Path | None:
    """Writes the result JSON and returns its path, or None when cancelled."""
    config = request(config)
    started = time.monotonic()
    options = datasets.parse_options(config.get("dataset_options", ""))
    data = datasets.open_dataset(config["dataset"], options)
    if not config["model"].lower().endswith(".onnx"):
        raise AdapterError("UNSUPPORTED_FORMAT", "Only ONNX models can be evaluated yet.")
    model = _Model(config["model"], parse_options(json.dumps(config.get("options") or {})))
    scorer = _SCORERS[data.task](config, data, model)
    chosen = _chosen(data, config, options)
    if not chosen:
        raise invalid("There are no samples in that split.")
    notes = []
    if len(chosen) > MAX_SAMPLES:
        notes.append(f"Only the first {MAX_SAMPLES:,} samples were evaluated.")
        chosen = chosen[:MAX_SAMPLES]
    used = skipped = failed = 0
    first_failure = ""
    step = max(1, len(chosen) // 200)
    for number, index in enumerate(chosen):
        if cancelled():
            return None
        sample = data.samples[index]
        try:
            picture = _read(sample)
        except (AdapterError, OSError):
            picture = None  # a bad file is counted, not fatal
        try:
            added = picture is not None and scorer.add(index, sample, picture)
        except AdapterError as error:
            # One bad sample must not lose the run, but a setup that never
            # works, or mostly fails, is an error the user has to see.
            failed += 1
            first_failure = first_failure or str(error)
            if (not used and failed >= SYSTEMATIC) or (
                failed >= 20 and failed > MAX_FAILED_SHARE * (number + 1)
            ):
                raise
            added = False
        if added:
            used += 1
        else:
            skipped += 1
        if number % step == 0:
            progress((number + 1) / len(chosen))
    if not used:
        raise invalid("No sample had both a readable image and a label.")
    if failed:
        notes.append(f"{failed} sample(s) failed to run and were skipped: {first_failure}")
    result = {
        "schema_version": SCHEMA_VERSION,
        "task": data.task,
        "split": config.get("split", ""),
        "evaluated": used,
        "skipped": skipped,
        "duration_s": round(time.monotonic() - started, 2),
        "settings": {
            # What really prepared the pictures: a model that fixes its own overrides the choice.
            "options": model.options,
            **{key: config.get(key) for key in ("mapping", "confidence", "overlap")},
        },
        "dataset_options": config.get("dataset_options", ""),
        "model_classes": model.names,
        "notes": notes,
        **scorer.finish(),
    }
    output = Path(config["output"])
    output.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=output.parent, suffix=".part")
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as file:
            json.dump(result, file, separators=(",", ":"), allow_nan=False)
        os.replace(temporary, output)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise
    return output
