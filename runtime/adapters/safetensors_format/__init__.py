"""SafeTensors adapter: a JSON header plus raw tensor bytes. Values are read
lazily with seeks; the file is never loaded whole and never modified."""

import json
import struct
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import tensor_record

MAX_HEADER_BYTES = 100 * 1024 * 1024
MAX_METADATA_ENTRIES = 200
MAX_METADATA_TEXT = 2000

# SafeTensors dtype name -> canonical name.
DTYPES = {
    "F64": "float64",
    "F32": "float32",
    "F16": "float16",
    "BF16": "bfloat16",
    "I64": "int64",
    "I32": "int32",
    "I16": "int16",
    "I8": "int8",
    "U64": "uint64",
    "U32": "uint32",
    "U16": "uint16",
    "U8": "uint8",
    "BOOL": "bool",
    "F8_E4M3": "float8_e4m3fn",
    "F8_E5M2": "float8_e5m2",
    "F8_E8M0": "float8_e8m0fnu",
    "C64": "complex64",
}


@dataclass(frozen=True)
class Entry:
    name: str
    source_dtype: str
    dtype: str
    shape: list[int]
    begin: int
    end: int


@dataclass(frozen=True)
class Header:
    size: int
    data_start: int
    entries: list[Entry]  # in file (offset) order
    index: dict[str, Entry]
    metadata: dict[str, str]


_CACHE = fs.SmallCache()


def _corrupt(message: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", message)


def _no_duplicates(pairs):
    seen: dict[str, Any] = {}
    for key, value in pairs:
        if key in seen:
            raise _corrupt("The header lists the same tensor name twice.")
        seen[key] = value
    return seen


def parse_header(handle, size: int) -> Header:
    if size < 8:
        raise _corrupt("The file is too small to be a SafeTensors file.")
    handle.seek(0)
    prefix = handle.read(8)
    if len(prefix) != 8:
        raise _corrupt("The file is too small to be a SafeTensors file.")
    (length,) = struct.unpack("<Q", prefix)
    if length > MAX_HEADER_BYTES:
        raise _corrupt("The SafeTensors header is larger than the 100 MiB limit.")
    if length < 2 or 8 + length > size:
        raise _corrupt("The SafeTensors header is truncated or has an invalid length.")
    raw = handle.read(length)
    if len(raw) != length or raw[:1] != b"{":
        raise _corrupt("The SafeTensors header is not a JSON object.")
    try:
        document = json.loads(raw.decode("utf-8"), object_pairs_hook=_no_duplicates)
    except AdapterError:
        raise
    except (ValueError, RecursionError) as error:
        raise _corrupt("The SafeTensors header is not valid JSON.") from error
    if not isinstance(document, dict):
        raise _corrupt("The SafeTensors header is not a JSON object.")

    metadata: dict[str, str] = {}
    declared = document.pop("__metadata__", None)
    if declared is not None:
        if not isinstance(declared, dict) or not all(isinstance(v, str) for v in declared.values()):
            raise _corrupt("The __metadata__ entry must map text to text.")
        for key in list(declared)[:MAX_METADATA_ENTRIES]:
            metadata[key[:MAX_METADATA_TEXT]] = declared[key][:MAX_METADATA_TEXT]

    data_start = 8 + length
    data_length = size - data_start
    entries: list[Entry] = []
    for number, (name, spec) in enumerate(document.items()):
        entries.append(_entry(name, spec, number, data_length))
    ordered = sorted(entries, key=lambda e: (e.begin, e.end))
    cursor = 0
    for entry in ordered:
        if entry.begin < cursor:
            raise _corrupt("Two tensors overlap in the SafeTensors data.")
        if entry.begin > cursor:
            raise _corrupt("The SafeTensors data has a gap between tensors.")
        cursor = entry.end
    if cursor != data_length:
        raise _corrupt("The tensor offsets do not match the size of the file.")
    return Header(size, data_start, ordered, {e.name: e for e in ordered}, metadata)


def _entry(name: str, spec: Any, number: int, data_length: int) -> Entry:
    where = f"tensor #{number + 1}"
    if not isinstance(spec, dict):
        raise _corrupt(f"The header entry for {where} is not an object.")
    source = spec.get("dtype")
    if not isinstance(source, str) or source not in DTYPES:
        raise _corrupt(f"{where.capitalize()} uses a data type this reader does not know.")
    shape = spec.get("shape")
    if not isinstance(shape, list):
        raise _corrupt(f"{where.capitalize()} has no valid shape.")
    numel = fs.checked_numel(shape)
    offsets = spec.get("data_offsets")
    if (
        not isinstance(offsets, list)
        or len(offsets) != 2
        or any(isinstance(o, bool) or not isinstance(o, int) for o in offsets)
    ):
        raise _corrupt(f"{where.capitalize()} has invalid data offsets.")
    begin, end = offsets
    if not 0 <= begin <= end <= data_length:
        raise _corrupt(f"{where.capitalize()} points outside the file.")
    canonical = DTYPES[source]
    if end - begin != numel * fs.itemsize_of(canonical):
        raise _corrupt(f"{where.capitalize()} has a byte size that does not match its shape.")
    return Entry(name, source, canonical, list(shape), begin, end)


def _header(path: str) -> tuple[Header, int]:
    key = fs.file_key(path)

    def build():
        handle, size = fs.open_file(path)
        with handle:
            return parse_header(handle, size)

    header = _CACHE.get(key, build)
    return header, header.size


class SafeTensorsAdapter:
    id = "safetensors"
    display_name = "SafeTensors"
    extensions = (".safetensors",)
    supports_inference = False

    def available(self) -> tuple[bool, str | None]:
        try:
            import numpy  # noqa: F401
        except ImportError:
            return False, "The 'numpy' package is not installed."
        return True, None

    def sniff(self, path: str) -> bool:
        data = fs.sniff_bytes(path)
        if len(data) < 10:
            return False
        (length,) = struct.unpack("<Q", data[:8])
        if not 2 <= length <= MAX_HEADER_BYTES:
            return False
        return data[8:9] == b"{"

    def inspect(self, path: str) -> dict[str, Any]:
        _, size = _header(path)
        return fs.weights_inspect(format_id=self.id, name=Path(path).stem, size=size, warnings=[])

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        header, size = _header(path)
        tensors = [
            tensor_record(e.name, e.shape, e.dtype, e.source_dtype, e.end - e.begin)
            for e in header.entries
        ]
        ir = fs.weights_only_ir(
            name=Path(path).stem,
            source_format=self.id,
            tensors=tensors,
            warnings=[],
            format_details={"metadata": header.metadata},
        )
        return ir, size

    def _locate(self, path: str, name: str):
        header, _ = _header(path)
        entry = header.index.get(name)
        if entry is None:
            raise fs.not_found_tensor()
        return header, entry

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        header, entry = self._locate(path, name)
        handle, _ = fs.open_file(path)
        with handle:
            return fs.region_slice(
                handle, header.data_start + entry.begin, entry.shape, entry.dtype, starts, lengths
            )

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict[str, Any]:
        header, entry = self._locate(path, name)
        handle, _ = fs.open_file(path)
        with handle:
            return fs.region_stats(
                handle,
                header.data_start + entry.begin,
                entry.shape,
                entry.dtype,
                is_active=is_active,
            )


ADAPTER = SafeTensorsAdapter()
