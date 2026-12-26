"""Describing, listing and showing a dataset (docs/architecture/datasets.md)."""

import hashlib
import io
import json
import math
import threading
from collections import Counter
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.datasets import loaders
from adapters.datasets.model import Dataset

SPLITS = ("train", "val", "test")
MAX_PAGE = 200
MAX_MEASURED = 3000  # images whose header is read for the size statistics
_CACHE_SIZE = 3
_lock = threading.Lock()
_cache: dict[tuple[str, str | None], Dataset] = {}


def parse_options(text: str) -> dict:
    try:
        options = json.loads(text) if text else {}
    except ValueError as error:
        raise AdapterError("INVALID_REQUEST", "The options are not valid JSON.") from error
    if not isinstance(options, dict):
        raise AdapterError("INVALID_REQUEST", "The options must be an object.")
    split = options.get("split")
    if split is not None:
        try:
            shares = [float(split.get(name, 0)) for name in SPLITS]
            seed = int(split.get("seed", 0))
        except (TypeError, ValueError, AttributeError) as error:
            raise AdapterError("INVALID_REQUEST", "The split is not valid.") from error
        if any(not 0 <= s <= 1 for s in shares) or not math.isclose(sum(shares), 1, abs_tol=1e-6):
            raise AdapterError("INVALID_REQUEST", "The split shares must add up to 1.")
        options["split"] = (shares, seed)
    target = options.get("target")
    if target is not None and not isinstance(target, str):
        raise AdapterError("INVALID_REQUEST", "'target' must be a column name.")
    return options


def open_dataset(path: str, options: dict, refresh: bool = False) -> Dataset:
    location = Path(path)
    if not location.is_absolute() or not location.exists():
        raise AdapterError("ARTIFACT_NOT_FOUND", "The dataset was not found.")
    key = (str(location), options.get("target"))
    with _lock:
        if refresh:
            _cache.pop(key, None)
        if key not in _cache:
            try:
                _cache[key] = loaders.load(location, options.get("target"))
            except OSError as error:
                raise AdapterError(
                    "ARTIFACT_NOT_FOUND", "The dataset could not be read."
                ) from error
            while len(_cache) > _CACHE_SIZE:
                _cache.pop(next(iter(_cache)))
        return _cache[key]


def split_of(data: Dataset, index: int, options: dict) -> str:
    """The dataset's split, or the project's: stable for a seed and file name."""
    chosen = options.get("split")
    if chosen is None:
        return data.samples[index].split
    shares, seed = chosen
    digest = hashlib.sha1(f"{seed}:{data.samples[index].name}".encode()).digest()
    point = int.from_bytes(digest[:6], "big") / 2**48
    return "train" if point < shares[0] else "val" if point < shares[0] + shares[1] else "test"


def _size(sample) -> tuple[int, int] | None:
    """From the annotations, else the image header (kept once read)."""
    if sample.size is None and sample.path is not None:
        from PIL import Image

        try:
            with Image.open(sample.path) as image:
                sample.size = image.size
        except Exception:  # an unreadable image is reported by the caller
            return None
    return sample.size


def _histogram(values: list[float], bins: int = 12) -> dict | None:
    if not values:
        return None
    low, high = min(values), max(values)
    width = (high - low) / bins or 1.0
    counts = [0] * bins
    for value in values:
        counts[min(int((value - low) / width), bins - 1)] += 1
    return {"min": round(low, 4), "max": round(high, 4), "counts": counts}


def _fractions(sample, box) -> tuple[float, float, float, float] | None:
    """A box as fractions of its image."""
    _, x, y, w, h = box
    if sample.normalised:
        return x, y, w, h
    size = _size(sample)
    if not size or size[0] <= 0 or size[1] <= 0:
        return None
    return x / size[0], y / size[1], w / size[0], h / size[1]


def describe(path: str, options_json: str = "", refresh: bool = False) -> dict:
    options = parse_options(options_json)
    data = open_dataset(path, options, refresh)
    per_split: Counter = Counter()
    per_class: Counter = Counter()
    class_split: dict[int, Counter] = {}
    per_image, areas, widths, heights = [], [], [], []
    boxes = unlabelled = measured = 0
    problems = list(data.problems)
    problem_count = data.problem_count

    def report(kind, sample, detail):
        nonlocal problem_count
        problem_count += 1
        if len(problems) < 500:
            problems.append({"kind": kind, "sample": sample, "detail": detail})

    step = max(1, len(data.samples) // MAX_MEASURED)
    for index, sample in enumerate(data.samples):
        split = split_of(data, index, options) or "unassigned"
        per_split[split] += 1
        labels = [b[0] for b in sample.boxes] if data.task == "detection" else []
        if data.task == "classification" and sample.label is not None:
            labels = [sample.label]
        for label in labels:
            per_class[label] += 1
            class_split.setdefault(label, Counter())[split] += 1
        if index % step == 0 and sample.path is not None:
            size = _size(sample)
            if size is None:
                report("unreadable image", index, sample.name)
            else:
                measured += 1
                widths.append(size[0])
                heights.append(size[1])
        if data.task != "detection":
            continue
        boxes += len(sample.boxes)
        unlabelled += not sample.boxes
        per_image.append(len(sample.boxes))
        for box in sample.boxes:
            found = _fractions(sample, box) if sample.normalised or sample.size else None
            if found is None:
                continue
            x, y, w, h = found
            if w <= 0 or h <= 0 or x < -0.01 or y < -0.01 or x + w > 1.01 or y + h > 1.01:
                report("box outside the image", index, f"{sample.name}: {data.classes[box[0]]}")
            areas.append(max(w, 0) * max(h, 0))

    values = [s.value for s in data.samples if s.value is not None]
    notes = list(data.notes)
    if step > 1:
        notes.append(f"Image sizes come from every {step}th image.")
    fingerprint = hashlib.sha1()
    for sample in data.samples:
        fingerprint.update(f"{sample.name}|{sample.label}|{sample.value}|{sample.boxes}\n".encode())
    return {
        "format": data.format,
        "task": data.task,
        "root": str(data.root),
        "fingerprint": fingerprint.hexdigest()[:16],
        "classes": [
            {"index": i, "name": name, "count": per_class[i], "splits": class_split.get(i, {})}
            for i, name in enumerate(data.classes)
        ],
        "sample_count": len(data.samples),
        "box_count": boxes,
        "unlabelled_count": unlabelled,
        "splits": dict(per_split),
        "own_splits": sorted({s.split for s in data.samples if s.split}),
        "boxes_per_image": _histogram(per_image),
        "box_area": _histogram(areas),
        "image_width": _histogram(widths),
        "image_height": _histogram(heights),
        "target": _histogram(values, 20),
        "measured_images": measured,
        "problems": problems,
        "problem_count": problem_count,
        "notes": notes,
    }


def _entry(data: Dataset, index: int, options: dict) -> dict:
    sample = data.samples[index]
    entry = {
        "id": index,
        "name": sample.name,
        "split": split_of(data, index, options),
        "has_image": sample.path is not None,
        "box_count": len(sample.boxes),
    }
    if sample.label is not None:
        entry["label"] = data.classes[sample.label]
    if sample.value is not None:
        entry["value"] = sample.value
    return entry


def list_samples(
    path: str,
    options_json: str = "",
    split: str = "",
    class_index: int | None = None,
    problems_only: bool = False,
    offset: int = 0,
    limit: int = 60,
) -> dict:
    options = parse_options(options_json)
    data = open_dataset(path, options)
    flagged = {p["sample"] for p in data.problems} if problems_only else None

    def wanted(index, sample):
        if split and split_of(data, index, options) != split:
            return False
        if flagged is not None and index not in flagged:
            return False
        if class_index is None:
            return True
        return sample.label == class_index or any(b[0] == class_index for b in sample.boxes)

    matches = [i for i, s in enumerate(data.samples) if wanted(i, s)]
    page = matches[offset : offset + min(limit or 60, MAX_PAGE)]
    return {"total": len(matches), "samples": [_entry(data, i, options) for i in page]}


def read_sample(path: str, options_json: str, sample_id: int, max_side: int) -> tuple[bytes, dict]:
    options = parse_options(options_json)
    data = open_dataset(path, options)
    if not 0 <= sample_id < len(data.samples):
        raise AdapterError("INVALID_REQUEST", "There is no such sample.")
    sample = data.samples[sample_id]
    picture = b""
    boxes = []
    if sample.path is not None:
        from PIL import Image

        side = min(max(max_side or 320, 32), 2048)
        try:
            with Image.open(sample.path) as image:
                sample.size = image.size
                small = image.convert("RGB")
            small.thumbnail((side, side))
            buffer = io.BytesIO()
            small.save(buffer, "JPEG", quality=85)
            picture = buffer.getvalue()
        except Exception as error:
            raise AdapterError("ARTIFACT_CORRUPT", "The image could not be read.") from error
    for box in sample.boxes:
        found = _fractions(sample, box)
        if found is None:
            continue
        x, y, w, h = found
        boxes.append(
            {
                "index": box[0],
                "label": data.classes[box[0]],
                "score": 1.0,
                "box": [round(v, 5) for v in (x, y, x + w, y + h)],
            }
        )
    detail = _entry(data, sample_id, options)
    detail.update(
        boxes=boxes,
        image_size=list(sample.size) if sample.size else None,
        row=sample.row,
    )
    return picture, detail
