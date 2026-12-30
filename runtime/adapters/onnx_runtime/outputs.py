"""Bounded summaries of model outputs and classification predictions."""

import base64
import math

import numpy as np

from adapters.onnx_runtime.common import MAX_FIRST_VALUES, STATS_LIMIT, clean_dim

_CHUNK = 1 << 20
_TEXT_LIMIT = 200
_NUMERIC = "biuf"


def _number(value, digits: int = 8):
    """A JSON-safe number: non-finite values become 'nan', 'inf' or '-inf'."""
    value = float(value)
    if math.isnan(value):
        return "nan"
    if math.isinf(value):
        return "inf" if value > 0 else "-inf"
    return float(f"{value:.{digits}g}")


def _safe(value):
    """A finite float, or None."""
    value = float(value)
    return value if math.isfinite(value) else None


def _stats(flat: np.ndarray, total: int) -> tuple[dict, list[str]]:
    """Exact statistics over up to STATS_LIMIT leading elements, computed in chunks."""
    notes: list[str] = []
    count = min(total, STATS_LIMIT)
    exact = count == total
    n, mean, m2 = 0, 0.0, 0.0
    low, high = math.inf, -math.inf
    nan_count = inf_count = 0
    for start in range(0, count, _CHUNK):
        chunk = flat[start : min(start + _CHUNK, count)].astype(np.float64, copy=False)
        nan = np.isnan(chunk)
        inf = np.isinf(chunk)
        nan_count += int(nan.sum())
        inf_count += int(inf.sum())
        finite = chunk[~(nan | inf)] if (nan.any() or inf.any()) else chunk
        if finite.size == 0:
            continue
        low, high = min(low, float(finite.min())), max(high, float(finite.max()))
        k = finite.size
        chunk_mean = float(finite.mean())
        chunk_m2 = float(((finite - chunk_mean) ** 2).sum())
        delta = chunk_mean - mean
        merged = n + k
        mean += delta * k / merged
        m2 += chunk_m2 + delta * delta * n * k / merged
        n = merged
    if not exact:
        notes.append(f"Statistics cover the first {STATS_LIMIT:,} of {total:,} elements only.")
    has = n > 0
    return {
        "min": _safe(low) if has else None,
        "max": _safe(high) if has else None,
        "mean": _safe(mean) if has else None,
        "std": _safe(math.sqrt(m2 / n)) if has else None,
        "nan_count": nan_count,
        "inf_count": inf_count,
        "exact": exact,
    }, notes


def _text(value) -> str:
    text = value.decode("utf-8", "replace") if isinstance(value, bytes) else str(value)
    return text if len(text) <= _TEXT_LIMIT else text[:_TEXT_LIMIT] + "..."


def summarize(name: str, value, with_stats: bool = True) -> tuple[dict, list[str]]:
    """The contract's per-output block and any notes about how it was bounded."""
    notes: list[str] = []
    if isinstance(value, np.ndarray):
        dtype = "string" if value.dtype.kind in "OUS" else value.dtype.name
        block = {"name": name, "dtype": dtype, "shape": [int(d) for d in value.shape]}
        flat = value.reshape(-1)
        if value.dtype.kind in _NUMERIC and with_stats:
            block["stats"], stat_notes = _stats(flat, flat.size)
            notes += [f"'{name}': {n}" for n in stat_notes]
        else:
            block["stats"] = None
        head = flat[:MAX_FIRST_VALUES]
        if value.dtype.kind == "b":
            block["first_values"] = [bool(v) for v in head]
        elif value.dtype.kind in "iu":
            block["first_values"] = [int(v) for v in head]
        elif value.dtype.kind == "f":
            digits = 5 if value.dtype.itemsize <= 2 else 8
            block["first_values"] = [_number(v, digits) for v in head]
        else:
            block["first_values"] = [_text(v) for v in head]
        block["values_truncated"] = flat.size > MAX_FIRST_VALUES
        return block, notes
    if isinstance(value, dict):
        items = list(value.items())[:MAX_FIRST_VALUES]
        return {
            "name": name,
            "dtype": "map",
            "shape": [len(value)],
            "stats": None,
            "first_values": [f"{_text(k)}: {_text(v)}" for k, v in items],
            "values_truncated": len(value) > MAX_FIRST_VALUES,
        }, notes
    if isinstance(value, list | tuple):
        return {
            "name": name,
            "dtype": "sequence",
            "shape": [len(value)],
            "stats": None,
            "first_values": [_text(v) for v in list(value)[:MAX_FIRST_VALUES]],
            "values_truncated": len(value) > MAX_FIRST_VALUES,
        }, notes
    return {
        "name": name,
        "dtype": type(value).__name__,
        "shape": [],
        "stats": None,
        "first_values": [_text(value)],
        "values_truncated": False,
    }, notes


def _softmax(scores: np.ndarray) -> np.ndarray:
    shifted = np.exp(scores - scores.max())
    return shifted / shifted.sum()


def classify(
    name: str, value, top_k: int, labels: list[str] | None
) -> tuple[dict | None, list[str]]:
    """A classification prediction when the output looks like class scores."""
    if not isinstance(value, np.ndarray) or value.dtype.kind != "f":
        return None, []
    shape = value.shape
    if not (len(shape) == 1 or (len(shape) == 2 and shape[0] == 1)) or shape[-1] < 2:
        return None, []
    scores = value.reshape(-1).astype(np.float64)
    if not np.isfinite(scores).all():
        return None, [f"'{name}' has non-finite values, so no prediction was made."]
    notes: list[str] = []
    probabilities = (
        bool(((scores >= 0) & (scores <= 1)).all()) and abs(float(scores.sum()) - 1.0) < 1e-3
    )
    if not probabilities:
        scores = _softmax(scores)
        notes.append("scores were softmaxed because the output did not sum to 1")
    k = min(top_k, scores.size)
    top = np.argpartition(-scores, k - 1)[:k] if k < scores.size else np.arange(scores.size)
    top = top[np.argsort(-scores[top], kind="stable")]
    entries = []
    for index in top:
        entry = {"index": int(index), "score": float(scores[index])}
        if labels and int(index) < len(labels):
            entry = {
                "index": int(index),
                "label": labels[int(index)],
                "score": float(scores[index]),
            }
        entries.append(entry)
    return {
        "output": name,
        "kind": "classification",
        "softmax_applied": not probabilities,
        "top_k": entries,
    }, notes


def input_summary(feed: dict[str, np.ndarray]) -> list[dict]:
    return [
        {
            "name": name,
            "dtype": "string" if array.dtype == object else array.dtype.name,
            "shape": [clean_dim(int(d)) for d in array.shape],
        }
        for name, array in feed.items()
    ]


# The most elements of one output that are sent whole, for comparing runs (4 MB as float32).
RAW_LIMIT = 1 << 20


def raw_outputs(results) -> list[dict]:
    """Every numeric output as little-endian float32 bytes (base64), for comparing two runs.
    An output that is not numeric or is larger than RAW_LIMIT is named with the reason instead."""
    blocks = []
    for name, value in results:
        if not isinstance(value, np.ndarray) or value.dtype.kind not in _NUMERIC:
            blocks.append({"name": name, "omitted": "not a numeric tensor"})
        elif value.size > RAW_LIMIT:
            blocks.append(
                {"name": name, "omitted": f"larger than {RAW_LIMIT:,} elements", "size": value.size}
            )
        else:
            data = np.ascontiguousarray(value, dtype="<f4").tobytes()
            blocks.append(
                {
                    "name": name,
                    "dtype": value.dtype.name,
                    "shape": [int(d) for d in value.shape],
                    "f32_base64": base64.b64encode(data).decode("ascii"),
                }
            )
    return blocks
