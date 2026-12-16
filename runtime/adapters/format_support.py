"""Helpers shared by the file-based format adapters (safetensors, numpy, gguf).

Everything here reads lazily with seeks: no function loads a whole file, and
every allocation is bounded by a limit from docs/architecture/formats.md before
it happens. Messages never contain bytes taken from the file.
"""

import itertools
import threading
from collections import OrderedDict
from collections.abc import Callable, Iterator
from pathlib import Path
from typing import Any, BinaryIO

from adapters.base.errors import AdapterError
from adapters.base.tensors import (
    MAX_TENSORS,
    STATS_CHUNK_ELEMENTS,
    STATS_EXACT_LIMIT,
    accumulate_stats,
    element_count,
    normalize_slice,
    values_to_json,
)

IR_SCHEMA_VERSION = "1.1"
SNIFF_BYTES = 64 * 1024
SAMPLE_BLOCK_ELEMENTS = 65536
SAMPLE_BLOCKS = 128
MAX_RANK = 64
MAX_DIM = 1 << 62

# Canonical dtype name -> numpy type code, for dtypes numpy reads natively.
PLAIN_DTYPES = {
    "float64": "f8",
    "float32": "f4",
    "float16": "f2",
    "int64": "i8",
    "int32": "i4",
    "int16": "i2",
    "int8": "i1",
    "uint64": "u8",
    "uint32": "u4",
    "uint16": "u2",
    "uint8": "u1",
    "bool": "b1",
}
# Dtypes converted to float32 on read (all conversions are lossless).
CONVERTED_DTYPES = {"bfloat16": 2, "float8_e4m3fn": 1, "float8_e5m2": 1, "float8_e8m0fnu": 1}
# Stored but without value support.
OPAQUE_DTYPES = {"complex64": 8, "complex128": 16}


def itemsize_of(canonical: str) -> int:
    import numpy as np

    if canonical in PLAIN_DTYPES:
        return np.dtype(PLAIN_DTYPES[canonical]).itemsize
    if canonical in CONVERTED_DTYPES:
        return CONVERTED_DTYPES[canonical]
    return OPAQUE_DTYPES[canonical]


def not_found() -> AdapterError:
    return AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")


def open_file(path: str) -> tuple[BinaryIO, int]:
    """Opens a regular file for reading; returns (handle, size)."""
    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise not_found()
    try:
        handle = file.open("rb")
        return handle, file.stat().st_size
    except OSError as error:
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error


def file_key(path: str) -> tuple[str, int, int]:
    try:
        info = Path(path).stat()
    except OSError as error:
        raise not_found() from error
    return path, info.st_mtime_ns, info.st_size


def sniff_bytes(path: str, count: int = SNIFF_BYTES) -> bytes:
    """The first bytes of a file (at most 64 KiB); b"" when it cannot be read."""
    try:
        with open(path, "rb") as handle:
            return handle.read(min(count, SNIFF_BYTES))
    except OSError:
        return b""


def read_exact(handle: BinaryIO, offset: int, count: int) -> bytes:
    handle.seek(offset)
    data = handle.read(count)
    if len(data) != count:
        raise AdapterError("ARTIFACT_CORRUPT", "The file ends before the data it describes.")
    return data


class SmallCache:
    """A few parsed headers keyed by (path, mtime, size), so scrolling through a
    tensor does not parse a large header again on every request."""

    def __init__(self, capacity: int = 4):
        self._capacity = capacity
        self._items: OrderedDict[Any, Any] = OrderedDict()
        self._lock = threading.Lock()

    def get(self, key, build: Callable[[], Any]):
        with self._lock:
            if key in self._items:
                self._items.move_to_end(key)
                return self._items[key]
        value = build()
        with self._lock:
            self._items[key] = value
            while len(self._items) > self._capacity:
                self._items.popitem(last=False)
        return value

    def clear(self):
        with self._lock:
            self._items.clear()


def checked_numel(shape: list[int]) -> int:
    """Element count with the rank and dimension sanity limits applied."""
    if len(shape) > MAX_RANK:
        raise AdapterError("ARTIFACT_CORRUPT", "A tensor has an implausible number of dimensions.")
    for dim in shape:
        if isinstance(dim, bool) or not isinstance(dim, int) or dim < 0 or dim > MAX_DIM:
            raise AdapterError("ARTIFACT_CORRUPT", "A tensor has an invalid shape.")
    return element_count(shape)


# -- reading values ----------------------------------------------------------


def _float8_table(kind: str):
    import numpy as np

    codes = np.arange(256, dtype=np.int64)
    table = np.zeros(256, dtype=np.float64)
    if kind == "float8_e4m3fn":
        sign, exp, man = codes >> 7, (codes >> 3) & 15, codes & 7
        sub = man / 8.0 * 2.0**-6
        norm = (1 + man / 8.0) * np.exp2(exp - 7.0)
        table = np.where(exp == 0, sub, norm)
        table = np.where((exp == 15) & (man == 7), np.nan, table)
    elif kind == "float8_e5m2":
        sign, exp, man = codes >> 7, (codes >> 2) & 31, codes & 3
        sub = man / 4.0 * 2.0**-14
        norm = (1 + man / 4.0) * np.exp2(exp - 15.0)
        table = np.where(exp == 0, sub, norm)
        table = np.where(exp == 31, np.where(man == 0, np.inf, np.nan), table)
    else:  # float8_e8m0fnu: unsigned power of two, 255 is NaN
        sign = np.zeros(256, dtype=np.int64)
        table = np.where(codes == 255, np.nan, np.exp2(codes - 127.0))
    return np.where(sign == 1, -table, table).astype(np.float32)


_TABLES: dict[str, Any] = {}


def decode(raw: bytes, canonical: str, byteorder: str = "<"):
    """Bytes to a native-endian 1-D numpy array. bfloat16 and the float8 types
    become float32 (every value is representable, so nothing is lost)."""
    import numpy as np

    if canonical in PLAIN_DTYPES:
        code = PLAIN_DTYPES[canonical]
        order = "|" if code in ("i1", "u1", "b1") else byteorder
        array = np.frombuffer(raw, dtype=np.dtype(order + code))
        return array.astype(array.dtype.newbyteorder("="), copy=False)
    if canonical == "bfloat16":
        wide = np.frombuffer(raw, dtype=np.dtype(byteorder + "u2")).astype(np.uint32) << 16
        return wide.view(np.float32)
    if canonical in CONVERTED_DTYPES:
        if canonical not in _TABLES:
            _TABLES[canonical] = _float8_table(canonical)
        return _TABLES[canonical][np.frombuffer(raw, dtype=np.uint8)]
    raise AdapterError("INVALID_REQUEST", f"values for {canonical} are not supported")


def conversion_note(canonical: str) -> str:
    if canonical in CONVERTED_DTYPES:
        return f"{canonical} values are shown as float32 numbers (lossless)."
    return ""


def slice_bounds(
    shape: list[int], starts: list[int], lengths: list[int]
) -> tuple[list[int], list[int]]:
    """`normalize_slice`, with the default slice clipped to the tensor: for an
    empty tensor it must never reach the bytes of a neighbouring one."""
    starts, lengths = normalize_slice(shape, starts, lengths)
    return starts, [min(n, d) for n, d in zip(lengths, shape, strict=True)]


def element_runs(
    shape: list[int], starts: list[int], lengths: list[int]
) -> Iterator[tuple[int, int]]:
    """(first element, count) of each contiguous run of a rectangular block of a
    C-order tensor. At most one run per element, so a validated slice (<= 4096
    elements) yields at most 4096 runs."""
    rank = len(shape)
    if rank == 0:
        yield 0, 1
        return
    if any(length == 0 for length in lengths):
        return
    strides = [1] * rank
    for index in range(rank - 2, -1, -1):
        strides[index] = strides[index + 1] * shape[index + 1]
    k = rank - 1
    while k > 0 and starts[k] == 0 and lengths[k] == shape[k]:
        k -= 1
    run = lengths[k] * strides[k]
    inner = starts[k] * strides[k]
    ranges = [range(starts[i], starts[i] + lengths[i]) for i in range(k)]
    for index in itertools.product(*ranges):
        yield inner + sum(i * strides[d] for d, i in enumerate(index)), run


def read_block(
    handle: BinaryIO,
    base: int,
    shape: list[int],
    itemsize: int,
    starts: list[int],
    lengths: list[int],
) -> bytes:
    """The bytes of a rectangular block of a C-order tensor stored at `base`,
    one seek and read per contiguous run. `starts`/`lengths` are validated."""
    return b"".join(
        read_exact(handle, base + first * itemsize, count * itemsize)
        for first, count in element_runs(shape, starts, lengths)
    )


def region_slice(
    handle: BinaryIO,
    base: int,
    shape: list[int],
    canonical: str,
    starts: list[int],
    lengths: list[int],
    byteorder: str = "<",
    fortran: bool = False,
) -> dict[str, Any]:
    """ReadTensorSlice for a tensor stored contiguously. `fortran` means
    column-major storage (the transpose of a row-major array of reversed shape)."""
    starts, lengths = slice_bounds(shape, starts, lengths)
    if fortran:
        stored = (shape[::-1], starts[::-1], lengths[::-1])
    else:
        stored = (shape, starts, lengths)
    raw = read_block(handle, base, stored[0], itemsize_of(canonical), stored[1], stored[2])
    values = decode(raw, canonical, byteorder).reshape(stored[2])
    if fortran:
        values = values.transpose()
    return {
        "dtype": canonical,
        "shape": lengths,
        "values": values_to_json(values),
        "exact": True,
        "note": conversion_note(canonical),
    }


def stream_chunks(
    read: Callable[[int, int], Any], numel: int, chunk: int = STATS_CHUNK_ELEMENTS
) -> Iterator[Any]:
    """Chunks covering `numel` elements exactly, or a strided sample of
    SAMPLE_BLOCKS blocks when the tensor is above the exact limit.
    `read(first_element, count)` returns a 1-D numpy array."""
    if numel <= STATS_EXACT_LIMIT:
        for first in range(0, numel, chunk):
            yield read(first, min(chunk, numel - first))
        return
    last = numel - SAMPLE_BLOCK_ELEMENTS
    for index in range(SAMPLE_BLOCKS):
        yield read(last * index // (SAMPLE_BLOCKS - 1), SAMPLE_BLOCK_ELEMENTS)


def region_stats(
    handle: BinaryIO,
    base: int,
    shape: list[int],
    canonical: str,
    byteorder: str = "<",
    is_active: Callable[[], bool] | None = None,
) -> dict[str, Any]:
    numel = element_count(shape)
    itemsize = itemsize_of(canonical)
    if canonical in OPAQUE_DTYPES:
        raise AdapterError("INVALID_REQUEST", f"values for {canonical} are not supported")

    def read(first: int, count: int):
        return decode(
            read_exact(handle, base + first * itemsize, count * itemsize), canonical, byteorder
        )

    return accumulate_stats(stream_chunks(read, numel), numel, is_active=is_active)


# -- weights-only IR ---------------------------------------------------------


def weights_only_ir(
    *,
    name: str,
    source_format: str,
    tensors: list[dict[str, Any]],
    warnings: list[str],
    format_details: dict[str, Any],
    framework: str | None = None,
    framework_version: str | None = None,
    partial: bool = False,
) -> dict[str, Any]:
    """The model IR 1.1 of a weights-only artifact (formats.md)."""
    warnings = list(warnings)
    if len(tensors) > MAX_TENSORS:
        warnings.append(
            f"{len(tensors) - MAX_TENSORS} tensors were left out of the list "
            f"(the limit is {MAX_TENSORS})."
        )
        tensors = tensors[:MAX_TENSORS]
    return {
        "schema_version": IR_SCHEMA_VERSION,
        "model": {
            "name": name,
            "source_format": source_format,
            "framework": framework,
            "framework_version": framework_version,
            "opsets": {},
            "support_level": "partial" if partial else "full",
            "warnings": warnings,
            "format_details": format_details,
            "graphs": [
                {
                    "id": "main",
                    "name": "main",
                    "parent_node": None,
                    "inputs": [],
                    "outputs": [],
                    "initializers": tensors,
                    "values": [],
                    "nodes": [],
                    "edges": [],
                }
            ],
        },
    }


def weights_inspect(
    *,
    format_id: str,
    name: str,
    size: int,
    warnings: list[str],
    framework: str = "",
    framework_version: str = "",
    partial: bool = False,
) -> dict[str, Any]:
    return {
        "format": format_id,
        "artifact_kind": "weights_only",
        "model_name": name,
        "framework": framework,
        "framework_version": framework_version,
        "support_level": "partial" if partial else "full",
        "warnings": list(warnings),
        "size_bytes": size,
        "node_count": 0,
    }


def not_found_tensor() -> AdapterError:
    return AdapterError("INVALID_REQUEST", "tensor not found")
