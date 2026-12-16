"""Helpers shared by every format adapter: tensor records, bounded slices,
JSON-safe values and exact chunked statistics.

Limits come from docs/architecture/formats.md.
"""

import math
from collections.abc import Iterable
from typing import Any

from adapters.base.errors import AdapterError

MAX_SLICE_ELEMENTS = 4096
MAX_TENSORS = 200_000
STATS_CHUNK_ELEMENTS = 4 * 1024 * 1024
STATS_EXACT_LIMIT = 64 * 1024 * 1024


def group_of(name: str) -> str:
    """Dotted prefix of a tensor name (`model.layers.0.attn.q.weight` gives
    `model.layers.0.attn.q`), for grouping in the UI."""
    head, _, _ = name.rpartition(".")
    return head


def tensor_record(
    name: str,
    shape: list[int],
    dtype: str,
    source_dtype: str,
    byte_size: int | None,
    *,
    quantization: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """A tensor in the IR (`graph.initializers`): metadata only, never values."""
    record: dict[str, Any] = {
        "name": name,
        "shape": [int(d) for d in shape],
        "dtype": dtype,
        "source_dtype": source_dtype,
        "provenance": "declared",
        "byte_size": None if byte_size is None else int(byte_size),
        "external": False,
        "group": group_of(name),
    }
    if quantization:
        record["quantization"] = quantization
    return record


def element_count(shape: list[int]) -> int:
    return math.prod(int(d) for d in shape)


def normalize_slice(
    shape: list[int], starts: list[int], lengths: list[int]
) -> tuple[list[int], list[int]]:
    """Validates a slice and returns (starts, lengths), one per dimension.

    Empty `starts` and `lengths` select the leading elements in row-major order:
    whole trailing dimensions are taken until the limit would be exceeded.
    Anything out of range, negative, or larger than MAX_SLICE_ELEMENTS raises
    INVALID_REQUEST.
    """
    rank = len(shape)
    if not starts and not lengths:
        return [0] * rank, _leading_lengths(shape)
    if len(starts) != rank or len(lengths) != rank:
        raise AdapterError(
            "INVALID_REQUEST", f"A slice needs one start and one length per dimension ({rank})."
        )
    total = 1
    for dim, start, length in zip(shape, starts, lengths, strict=True):
        if start < 0 or length < 0 or start > dim or length > dim - start:
            raise AdapterError("INVALID_REQUEST", "The slice is outside the tensor.")
        total *= length
    if total > MAX_SLICE_ELEMENTS:
        raise AdapterError(
            "INVALID_REQUEST",
            f"A slice may have at most {MAX_SLICE_ELEMENTS} elements; this one has {total}.",
        )
    return list(starts), list(lengths)


def _leading_lengths(shape: list[int]) -> list[int]:
    """Lengths of a rectangular slice from the origin holding at most
    MAX_SLICE_ELEMENTS elements, as many leading rows as fit."""
    rank = len(shape)
    if rank == 0:
        return []
    if 0 in shape:
        # No elements at all. Keep the other dimensions' extents (clipped), the
        # zero one stays zero, so no length can point past the data.
        return [min(dim, MAX_SLICE_ELEMENTS) for dim in shape]
    # Smallest k such that the trailing dimensions from k fit on their own.
    k = rank - 1
    inner = max(shape[k], 1)
    while k > 0 and inner * max(shape[k - 1], 1) <= MAX_SLICE_ELEMENTS:
        k -= 1
        inner *= max(shape[k], 1)
    lengths = [1] * rank
    for index in range(k, rank):
        lengths[index] = shape[index]
    if k > 0 or inner > MAX_SLICE_ELEMENTS:
        # Take as many rows of the dimension before k as fit.
        if inner <= MAX_SLICE_ELEMENTS:
            lengths[k - 1] = min(shape[k - 1], max(MAX_SLICE_ELEMENTS // inner, 1))
        else:
            lengths[k] = min(shape[k], MAX_SLICE_ELEMENTS)
    return lengths


def json_value(value: Any) -> Any:
    """A Python/numpy scalar as a JSON value. Non-finite floats become strings."""
    if isinstance(value, bool):
        return value
    if hasattr(value, "item"):
        value = value.item()
    if isinstance(value, float):
        if math.isnan(value):
            return "nan"
        if math.isinf(value):
            return "inf" if value > 0 else "-inf"
        return value
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


def values_to_json(array: Any) -> list[Any]:
    """Flat, row-major JSON values of a (small) numpy array."""
    return [json_value(v) for v in array.reshape(-1).tolist()]


def accumulate_stats(
    chunks: Iterable[Any], total_elements: int, *, is_active: Any = None
) -> dict[str, Any]:
    """Statistics over numpy chunks, without holding more than one at a time.

    `chunks` yields 1-D numpy arrays. `total_elements` is the tensor's size;
    when it exceeds STATS_EXACT_LIMIT the caller should pass a strided sample
    and this reports `exact: false`. Non-finite values are counted and left out
    of min/max/mean/std. Raises TASK_CANCELLED-style INTERNAL_ERROR never: a
    cancelled call just stops and returns what it has, marked inexact.
    """
    import numpy as np

    count = finite = nan = inf = zeros = 0
    low = math.inf
    high = -math.inf
    total = 0.0
    total_sq = 0.0
    cancelled = False
    for chunk in chunks:
        if is_active is not None and not is_active():
            cancelled = True
            break
        values = np.asarray(chunk).reshape(-1)
        if values.dtype == bool:
            values = values.astype(np.uint8)
        if values.dtype.kind not in "fiu":
            raise AdapterError("INVALID_REQUEST", "Statistics need a numeric tensor.")
        count += values.size
        zeros += int(np.count_nonzero(values == 0))
        if values.dtype.kind == "f":
            wide = values.astype(np.float64, copy=False)
            nan_mask = np.isnan(wide)
            inf_mask = np.isinf(wide)
            nan += int(nan_mask.sum())
            inf += int(inf_mask.sum())
            wide = wide[~(nan_mask | inf_mask)]
        else:
            wide = values.astype(np.float64, copy=False)
        if wide.size:
            finite += wide.size
            low = min(low, float(wide.min()))
            high = max(high, float(wide.max()))
            total += float(wide.sum())
            total_sq += float(np.square(wide).sum())
    mean = total / finite if finite else None
    variance = max(total_sq / finite - mean * mean, 0.0) if finite else None
    exact = not cancelled and count == total_elements and total_elements <= STATS_EXACT_LIMIT
    return {
        "min": low if finite else None,
        "max": high if finite else None,
        "mean": mean,
        "std": math.sqrt(variance) if variance is not None else None,
        "nan_count": nan,
        "inf_count": inf,
        "zero_count": zeros,
        "element_count": int(total_elements),
        "sampled_elements": int(count),
        "exact": bool(exact),
    }
