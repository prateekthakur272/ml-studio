"""Boxes from any object detector's outputs.

Layouts are recognised, not model families:

- `separate`: a boxes output `[N, 4]` with a scores output (`[N]`, or
  `[N, classes]`) and optionally a labels output (torchvision, DETR, TF).
- one output `[1, A, B]`, rows or columns being candidates: `combined`
  (4 box values, then a score per class), `objectness` (4, objectness, then
  classes) or `rows6` (corners, score, class).

Detection is automatic when the outputs say so (`separate` by name) or the
model's metadata does. Otherwise the user selects it: a lone 3D output could
just as well be an embedding.
"""

import ast
from dataclasses import dataclass

import numpy as np

from adapters.base.errors import AdapterError

TASKS = ("auto", "detection", "classification")
LAYOUTS = ("auto", "combined", "objectness", "rows6")
BOX_FORMATS = ("auto", "xyxy", "cxcywh", "yxyx")
CONFIDENCE = 0.25
OVERLAP = 0.45
MAX_BOXES = 100
MAX_CANDIDATES = 3000  # best scores kept before overlaps are removed
MAX_RAW = 1500  # candidates sent when the client removes overlaps itself
_MAX_METADATA = 1 << 20


@dataclass(frozen=True)
class Settings:
    task: str = "auto"
    layout: str = "auto"
    box_format: str = "auto"
    confidence: float = CONFIDENCE
    overlap: float = OVERLAP
    max_boxes: int = MAX_BOXES
    agnostic: bool = False  # overlaps count across classes too
    classes: tuple[int, ...] | None = None  # keep only these classes
    raw: bool = False  # every candidate above the confidence, overlaps kept


@dataclass(frozen=True)
class Declared:
    """What the model's metadata says about itself."""

    detector: bool = False
    names: list[str] | None = None
    # The exporter (Ultralytics records a stride) fixes the preprocessing too.
    fixed_input: bool = False
    # The model subtracts the mean and divides by the deviation itself.
    normalises: bool = False


def settings(options: dict) -> Settings:
    block = options.get("detection") or {}
    if not isinstance(block, dict):
        raise AdapterError("INVALID_REQUEST", "'detection' must be an object.")

    def choice(source, key, allowed):
        value = source.get(key, "auto")
        if value not in allowed:
            raise AdapterError("INVALID_REQUEST", f"'{key}' must be one of: {', '.join(allowed)}.")
        return value

    def fraction(key, default):
        value = block.get(key, default)
        if type(value) not in (int, float) or not 0 <= value <= 1:
            raise AdapterError("INVALID_REQUEST", f"'{key}' must be a number from 0 to 1.")
        return float(value)

    most = block.get("max_boxes", MAX_BOXES)
    if type(most) is not int or not 1 <= most <= 300:
        raise AdapterError("INVALID_REQUEST", "'max_boxes' must be a whole number from 1 to 300.")
    only = block.get("classes")
    if only is not None and not (
        isinstance(only, list)
        and len(only) <= 100_000
        and all(type(c) is int and c >= 0 for c in only)
    ):
        raise AdapterError("INVALID_REQUEST", "'classes' must be a list of class numbers.")
    for key in ("agnostic", "raw"):
        if not isinstance(block.get(key, False), bool):
            raise AdapterError("INVALID_REQUEST", f"'{key}' must be true or false.")
    return Settings(
        choice(options, "task", TASKS),
        choice(block, "layout", LAYOUTS),
        choice(block, "box_format", BOX_FORMATS),
        fraction("confidence", CONFIDENCE),
        fraction("overlap", OVERLAP),
        most,
        block.get("agnostic", False),
        None if only is None else tuple(only),
        block.get("raw", False),
    )


def declared(session) -> Declared:
    metadata = session.get_modelmeta().custom_metadata_map
    names = None
    text = metadata.get("names", "")
    if text and len(text) <= _MAX_METADATA:
        try:
            found = ast.literal_eval(text)  # literals only; nothing is executed
            names = [str(found[i]) for i in range(len(found))]
        except (ValueError, SyntaxError, KeyError, TypeError, RecursionError):
            pass
    detector = metadata.get("task") == "detect"
    # What ML Studio trains or builds from weights carries the normalisation inside.
    normalises = metadata.get("trained_by") == "ML Studio"
    return Declared(detector, names, detector and "stride" in metadata, normalises)


def own_normalisation(options: dict) -> dict:
    """Pixels as 0 to 1, for a model that normalises them itself: normalising here as well would do
    it twice."""
    return {**options, "normalize": {"preset": "unit"}, "channel_order": "rgb"}


OWN_NORMALISATION = "This model normalises its own input, so pixels were fed as 0 to 1."


def fixed_options(options: dict) -> dict:
    return {**options, "resize": "letterbox", "normalize": {"preset": "unit"},
            "channel_order": "rgb"}  # fmt: skip


def _named(results: dict, *words: str):
    for name, value in results.items():
        if any(word in name.lower() for word in words):
            return name, value
    return None


def _squeeze(array, ndim: int):
    """Without the leading batch of one, when there is one."""
    if isinstance(array, np.ndarray) and array.ndim == ndim + 1 and array.shape[0] == 1:
        array = array[0]
    return array if isinstance(array, np.ndarray) and array.ndim == ndim else None


def _probabilities(values: np.ndarray) -> np.ndarray:
    if values.size and (values.min() < 0 or values.max() > 1):
        return 1.0 / (1.0 + np.exp(-np.clip(values, -50, 50)))
    return values


def _separate(results: dict):
    """`(output name, boxes, scores, class ids, default box format)` or None."""
    boxes = _named(results, "box")
    scores = _named(results, "score", "logit", "conf")
    if boxes is None or scores is None:
        return None
    name, corners = boxes[0], _squeeze(boxes[1], 2)
    if corners is None or corners.shape[1] != 4:
        return None
    count = corners.shape[0]
    table = _squeeze(scores[1], 2)
    flat = _squeeze(scores[1], 1)
    labels = _named(results, "label", "class_id", "classes", "class_ids")
    if table is not None and table.shape[0] == count and table.shape[1] > 1:
        table = _probabilities(table.astype(np.float32))
        ids, best = table.argmax(axis=1), table.max(axis=1)
    elif flat is not None and flat.shape[0] == count:
        best = flat.astype(np.float32)
        found = None if labels is None else _squeeze(labels[1], 1)
        usable = found is not None and found.shape[0] == count
        ids = found.astype(np.int64) if usable else np.zeros(count, np.int64)
    else:
        return None
    lower = name.lower()
    style = "yxyx" if "detection_box" in lower else "cxcywh" if "pred_box" in lower else "xyxy"
    return name, corners, best, ids, style


def _single(name: str, output, layout: str, classes: int | None):
    rows = _squeeze(output, 2)
    if rows is None or output.ndim != 3:
        return None
    widths = {4 + classes, 5 + classes, 6} if classes else set()
    # Candidates far outnumber the values describing each one.
    if rows.shape[1] not in widths and (
        rows.shape[0] in widths or rows.shape[0] < rows.shape[1]
    ):  # fmt: skip
        rows = rows.T
    width = rows.shape[1]
    if width < 5:
        return None
    rows = rows.astype(np.float32)
    if layout == "auto":
        if width == 6 and np.all(rows[:, 5] == np.round(rows[:, 5])) and classes != 2:
            layout = "rows6"
        else:
            layout = "objectness" if classes and width == 5 + classes else "combined"
    if layout == "rows6":
        if width != 6:
            return None
        ids = np.nan_to_num(rows[:, 5]).astype(np.int64)
        return name, rows[:, :4], rows[:, 4], ids, "xyxy"
    start = 5 if layout == "objectness" else 4
    if width <= start:
        return None
    table = _probabilities(rows[:, start:])
    ids, best = table.argmax(axis=1), table.max(axis=1)
    if layout == "objectness":
        best = best * _probabilities(rows[:, 4])
    return name, rows[:, :4], best, ids, "cxcywh"


def _overlaps(box: np.ndarray, others: np.ndarray) -> np.ndarray:
    top_left = np.maximum(box[:2], others[:, :2])
    bottom_right = np.minimum(box[2:], others[:, 2:])
    shared = np.clip(bottom_right - top_left, 0, None).prod(axis=1)
    areas = (others[:, 2:] - others[:, :2]).prod(axis=1)
    union = (box[2:] - box[:2]).prod() + areas - shared
    return shared / np.maximum(union, 1e-9)


def _suppress(boxes, scores, classes, overlap: float, limit: int, agnostic: bool) -> list[int]:
    """Non-maximum suppression, best first: within each class, or across them."""
    order = np.argsort(-scores, kind="stable")
    kept: list[int] = []
    while order.size and len(kept) < limit:
        best, rest = order[0], order[1:]
        kept.append(int(best))
        crowded = _overlaps(boxes[best], boxes[rest]) > overlap
        if not agnostic:
            crowded &= classes[rest] == classes[best]
        order = rest[~crowded]
    return kept


def _corners(boxes: np.ndarray, style: str) -> np.ndarray:
    if style == "cxcywh":
        centre, size = boxes[:, :2], boxes[:, 2:]
        return np.concatenate([centre - size / 2, centre + size / 2], axis=1)
    return boxes[:, [1, 0, 3, 2]] if style == "yxyx" else boxes


def _to_image(corners, image_size, input_size, resize: str) -> np.ndarray:
    """From the model's input pixels to fractions of the original image."""
    (width, height), (wide, high) = image_size, input_size
    if resize == "stretch":
        return np.clip(corners / np.tile([wide, high], 2), 0.0, 1.0)
    fit = min if resize == "letterbox" else max
    scale = fit(wide / width, high / height)
    # Letterbox pads (a positive shift to remove); crop cuts (one to add back).
    shift = [(wide - round(width * scale)) // 2, (high - round(height * scale)) // 2]
    return np.clip((corners - np.tile(shift, 2)) / scale / np.tile([width, height], 2), 0.0, 1.0)


def decode(
    results: list[tuple[str, object]],
    how: Settings,
    model: Declared,
    labels: list[str] | None,
    image_size: tuple[int, int],
    input_size: tuple[int, int],
    resize: str,
) -> dict | None:
    """The prediction block, or None when this is not (or not readably) a detector."""
    if how.task == "classification":
        return None
    outputs = dict(results)
    names = labels or model.names
    found = _separate(outputs)
    if found is None and (how.task == "detection" or model.detector):
        for name, value in results:
            if isinstance(value, np.ndarray) and value.dtype.kind == "f":
                found = _single(name, value, how.layout, len(names) if names else None)
                if found is not None:
                    break
    if found is None:
        return None
    name, boxes, scores, ids, style = found
    boxes = boxes.astype(np.float32)
    wanted = np.isfinite(boxes).all(axis=1) & (scores >= how.confidence) & (ids >= 0)
    if how.classes is not None:
        wanted &= np.isin(ids, np.array(how.classes, dtype=np.int64))
    keep = np.flatnonzero(wanted)
    keep = keep[np.argsort(-scores[keep], kind="stable")][: MAX_RAW if how.raw else MAX_CANDIDATES]
    boxes, scores, ids = boxes[keep], scores[keep], ids[keep]
    boxes = _corners(boxes, style if how.box_format == "auto" else how.box_format)
    if boxes.size and np.abs(boxes).max() <= 1.5:  # already fractions of the input
        boxes = boxes * np.tile(np.array(input_size, np.float32), 2)
    placed = _to_image(boxes, image_size, input_size, resize)

    def label(index: int) -> str:
        return names[index] if names and index < len(names) else f"class {index}"

    return {
        "output": name,
        "kind": "detection",
        "softmax_applied": False,
        "top_k": [],
        "image_size": list(image_size),
        "boxes": [
            {
                "index": int(ids[i]),
                "label": label(int(ids[i])),
                "score": round(float(scores[i]), 4),
                "box": [round(float(v), 5) for v in placed[i]],
            }
            for i in (
                range(len(scores))
                if how.raw
                else _suppress(boxes, scores, ids, how.overlap, how.max_boxes, how.agnostic)
            )
        ],
        "raw": how.raw,
    }
