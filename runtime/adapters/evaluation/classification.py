"""Classification scores, from the class probabilities of each sample."""

import numpy as np

MAX_CURVE_POINTS = 101
MAX_MATRIX_CLASSES = 200
BINS = 10


def _ratio(top: float, bottom: float) -> float | None:
    return round(float(top) / float(bottom), 6) if bottom else None


def _mean(values: list) -> float | None:
    found = [v for v in values if v is not None]
    return round(sum(found) / len(found), 6) if found else None


def precision_recall(scores: np.ndarray, positive: np.ndarray) -> tuple[list, float | None]:
    """`[recall, precision]` points and the average precision for one class."""
    total = int(positive.sum())
    if not total:
        return [], None
    order = np.argsort(-scores, kind="stable")
    hits = np.cumsum(positive[order])
    precision = hits / np.arange(1, len(order) + 1)
    recall = hits / total
    # Area under the curve with precision made non-increasing.
    ceiling = np.maximum.accumulate(precision[::-1])[::-1]
    average = float(np.sum(np.diff(np.concatenate([[0.0], recall])) * ceiling))
    picked = np.unique(np.linspace(0, len(order) - 1, MAX_CURVE_POINTS).astype(int))
    points = [[round(float(recall[i]), 5), round(float(precision[i]), 5)] for i in picked]
    return points, round(average, 6)


def scores(truth: np.ndarray, probabilities: np.ndarray, classes: list[str]) -> dict:
    """`truth` holds class indices; `probabilities` is samples by classes."""
    count = len(classes)
    predicted = probabilities.argmax(axis=1)
    confidence = probabilities.max(axis=1)
    correct = predicted == truth
    matrix = np.zeros((count, count), np.int64)
    np.add.at(matrix, (truth, predicted), 1)
    per_class, curves = [], []
    for index, name in enumerate(classes):
        hit = int(matrix[index, index])
        support, claimed = int(matrix[index].sum()), int(matrix[:, index].sum())
        precision, recall = _ratio(hit, claimed), _ratio(hit, support)
        points, average = precision_recall(probabilities[:, index], truth == index)
        per_class.append(
            {
                "name": name,
                "support": support,
                "precision": precision,
                "recall": recall,
                "f1": _ratio(2 * hit, support + claimed),
                "ap": average,
            }
        )
        curves.append({"name": name, "points": points})

    present = [c for c in per_class if c["support"]]
    weights = sum(c["support"] for c in present)
    metrics = {
        "accuracy": _ratio(correct.sum(), len(truth)),
        "precision": _mean([c["precision"] or 0.0 for c in present]),
        "recall": _mean([c["recall"] for c in present]),
        "f1": _mean([c["f1"] or 0.0 for c in present]),
        "weighted_f1": _ratio(sum((c["f1"] or 0) * c["support"] for c in present), weights),
    }
    if count > 5:
        best = np.argsort(-probabilities, axis=1, kind="stable")[:, :5]
        metrics["top5_accuracy"] = _ratio((best == truth[:, None]).any(axis=1).sum(), len(truth))

    bins = np.minimum((confidence * BINS).astype(int), BINS - 1)
    calibration, gap = [], 0.0
    for number in range(BINS):
        inside = bins == number
        if inside.any():
            mean_confidence = float(confidence[inside].mean())
            accuracy = float(correct[inside].mean())
            gap += inside.sum() / len(truth) * abs(mean_confidence - accuracy)
            calibration.append([round(mean_confidence, 5), round(accuracy, 5), int(inside.sum())])
    metrics["calibration_error"] = round(gap, 6)
    histogram = lambda chosen: np.bincount(bins[chosen], minlength=BINS).tolist()  # noqa: E731
    return {
        "metrics": metrics,
        "classes": per_class,
        "confusion": {"labels": classes, "matrix": matrix.tolist()}
        if count <= MAX_MATRIX_CLASSES
        else None,
        "pr_curves": curves,
        "confidence": {"correct": histogram(correct), "wrong": histogram(~correct)},
        "calibration": calibration,
    }
