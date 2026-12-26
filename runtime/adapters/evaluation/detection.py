"""Detection scores: COCO mean average precision by pycocotools, and precision,
recall, F1 and confusion at an overlap of 0.5 by confidence."""

import contextlib
import io

import numpy as np

MATCH_OVERLAP = 0.5
THRESHOLDS = [round(t / 20, 2) for t in range(1, 20)]  # 0.05 ... 0.95
MAX_MATRIX_CLASSES = 200


def _ratio(top, bottom) -> float | None:
    return round(float(top) / float(bottom), 6) if bottom else None


def overlaps(box, others: np.ndarray) -> np.ndarray:
    """IoU of one `(x1, y1, x2, y2)` box with each of the others."""
    top_left = np.maximum(box[:2], others[:, :2])
    bottom_right = np.minimum(box[2:], others[:, 2:])
    shared = np.clip(bottom_right - top_left, 0, None).prod(axis=1)
    areas = (others[:, 2:] - others[:, :2]).prod(axis=1)
    union = (box[2] - box[0]) * (box[3] - box[1]) + areas - shared
    return shared / np.maximum(union, 1e-9)


def match(truth: list, predicted: list, same_class: bool = True) -> list[tuple[int, int | None]]:
    """For each prediction, best first, the truth box it takes or None.

    Boxes are `(class, score, x1, y1, x2, y2)`; truth scores are ignored."""
    order = sorted(range(len(predicted)), key=lambda i: -predicted[i][1])
    corners = np.array([t[2:6] for t in truth], np.float64).reshape(-1, 4)
    free = np.ones(len(truth), bool)
    found = []
    for i in order:
        best = None
        if len(truth):
            value = overlaps(np.array(predicted[i][2:6]), corners)
            allowed = free.copy()
            if same_class:
                allowed &= np.array([t[0] == predicted[i][0] for t in truth])
            value = np.where(allowed, value, -1.0)
            if value.max() >= MATCH_OVERLAP:
                best = int(value.argmax())
                free[best] = False
        found.append((i, best))
    return found


def _coco(images: list, classes: list[str]) -> tuple[dict, list, list]:
    """mAP numbers, per class AP and precision-recall curves at IoU 0.5."""
    from pycocotools.coco import COCO
    from pycocotools.cocoeval import COCOeval

    def record(image_id, box):
        label, score, x1, y1, x2, y2 = box
        return {
            "image_id": image_id,
            "category_id": label + 1,
            "bbox": [x1, y1, x2 - x1, y2 - y1],
            "area": (x2 - x1) * (y2 - y1),
            "score": score,
            "iscrowd": 0,
        }

    annotations = [record(i, b) for i, (truth, _) in enumerate(images, 1) for b in truth]
    for number, annotation in enumerate(annotations, 1):
        annotation["id"] = number
    detections = [record(i, b) for i, (_, found) in enumerate(images, 1) for b in found]
    empty = [None] * len(classes)
    if not annotations or not detections:
        zero = 0.0 if annotations else None
        return {"map": zero, "map50": zero, "map75": zero}, empty, [[] for _ in classes]
    with contextlib.redirect_stdout(io.StringIO()):
        truth = COCO()
        truth.dataset = {
            "images": [{"id": i} for i in range(1, len(images) + 1)],
            "annotations": annotations,
            "categories": [{"id": i + 1, "name": n} for i, n in enumerate(classes)],
        }
        truth.createIndex()
        run = COCOeval(truth, truth.loadRes(detections), "bbox")
        run.evaluate()
        run.accumulate()
        run.summarize()
    # precision[iou, recall, class, area, max detections]
    precision = run.eval["precision"][:, :, :, 0, -1]

    def average(values):
        values = values[values > -1]
        return round(float(values.mean()), 6) if values.size else None

    summary = {
        "map": average(precision),
        "map50": average(precision[0]),
        "map75": average(precision[5]),
    }
    per_class = [
        (average(precision[0, :, k]), average(precision[:, :, k])) for k in range(len(classes))
    ]
    curves = [
        [[round(float(r), 3), round(float(p), 5)]
         for r, p in zip(run.params.recThrs, precision[0, :, k], strict=True) if p > -1]
        for k in range(len(classes))
    ]  # fmt: skip
    return summary, per_class, curves


def scores(images: list, classes: list[str], confidence: float) -> dict:
    """`images` is `[(truth boxes, predicted boxes)]`, in pixels."""
    count = len(classes)
    truth_count = np.zeros(count, np.int64)
    ranked: list[tuple[float, int, bool]] = []  # score, class, matched
    matrix = np.zeros((count + 1, count + 1), np.int64)  # last: nothing there
    for truth, predicted in images:
        for box in truth:
            truth_count[box[0]] += 1
        for i, taken in match(truth, predicted):
            ranked.append((predicted[i][1], predicted[i][0], taken is not None))
        shown = [p for p in predicted if p[1] >= confidence]
        missed = set(range(len(truth)))
        for i, taken in match(truth, shown, same_class=False):
            actual = count if taken is None else truth[taken][0]
            matrix[actual, shown[i][0]] += 1
            missed.discard(taken)
        for index in missed:
            matrix[truth[index][0], count] += 1

    values = np.array([r[0] for r in ranked], np.float64)
    labels = np.array([r[1] for r in ranked], np.int64)
    hits = np.array([r[2] for r in ranked], bool)

    def at(threshold, chosen=None):
        kept = values >= threshold
        if chosen is not None:
            kept &= labels == chosen
        right = int(hits[kept].sum())
        total = int(truth_count.sum() if chosen is None else truth_count[chosen])
        return (
            _ratio(right, kept.sum()),
            _ratio(right, total),
            _ratio(2 * right, kept.sum() + total),
        )

    by_confidence = [[t, *at(t)] for t in THRESHOLDS]
    summary, per_class_ap, curves = _coco(images, classes)
    precision, recall, f1 = at(confidence)
    best = max(by_confidence, key=lambda row: row[3] or 0, default=None)
    rows = []
    for index, name in enumerate(classes):
        class_precision, class_recall, class_f1 = at(confidence, index)
        ap50, ap = per_class_ap[index] or (None, None)
        rows.append(
            {
                "name": name,
                "support": int(truth_count[index]),
                "precision": class_precision,
                "recall": class_recall,
                "f1": class_f1,
                "ap": ap,
                "ap50": ap50,
            }
        )
    return {
        "metrics": {
            **summary,
            "precision": precision,
            "recall": recall,
            "f1": f1,
            "best_confidence": best[0] if best and best[3] else None,
        },
        "classes": rows,
        "confusion": {"labels": [*classes, "(nothing)"], "matrix": matrix.tolist()}
        if count <= MAX_MATRIX_CLASSES
        else None,
        "pr_curves": [{"name": n, "points": p} for n, p in zip(classes, curves, strict=True)],
        "by_confidence": by_confidence,
    }
