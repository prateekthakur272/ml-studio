"""The GGUF container (versions 2 and 3, little-endian): header, metadata and
tensor table. Every count, length and offset is checked against the file size
and the limits of docs/architecture/formats.md before it is used."""

import struct
from dataclasses import dataclass
from typing import Any

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import MAX_TENSORS, json_value
from adapters.gguf_format.types import TYPES, GgmlType

MAX_METADATA_READ = 100_000
MAX_METADATA_RETURNED = 500
MAX_STRING_BYTES = 1024 * 1024
MAX_TEXT = 500
MAX_DIMS = 8
MAX_ARRAY_DEPTH = 3
DEFAULT_ALIGNMENT = 32
MAX_ALIGNMENT = 1 << 20

# Value type id -> (name, struct code) for fixed-size values.
_SCALARS = {
    0: ("uint8", "<B"),
    1: ("int8", "<b"),
    2: ("uint16", "<H"),
    3: ("int16", "<h"),
    4: ("uint32", "<I"),
    5: ("int32", "<i"),
    6: ("float32", "<f"),
    7: ("bool", "<B"),
    10: ("uint64", "<Q"),
    11: ("int64", "<q"),
    12: ("float64", "<d"),
}
_STRING, _ARRAY = 8, 9


@dataclass(frozen=True)
class Tensor:
    name: str
    type_id: int
    ggml: GgmlType | None  # None for a type this reader does not know
    shape: list[int]  # logical (row-major), the reverse of the stored dims
    offset: int  # absolute file offset of the data
    nbytes: int | None


@dataclass(frozen=True)
class GgufFile:
    size: int
    version: int
    alignment: int
    metadata: list[tuple[str, Any]]  # the first MAX_METADATA_RETURNED
    metadata_total: int
    architecture: str
    model_name: str
    tensors: list[Tensor]
    index: dict[str, Tensor]
    unknown_types: int


def corrupt(message: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", message)


class _Reader:
    def __init__(self, handle, size: int):
        self.handle = handle
        self.size = size
        self.position = 0

    def remaining(self) -> int:
        return self.size - self.position

    def bytes(self, count: int) -> bytes:
        if count > self.remaining():
            raise corrupt("The GGUF file is truncated.")
        data = self.handle.read(count)
        if len(data) != count:
            raise corrupt("The GGUF file is truncated.")
        self.position += count
        return data

    def skip(self, count: int) -> None:
        if count > self.remaining():
            raise corrupt("The GGUF file is truncated.")
        self.position += count
        self.handle.seek(self.position)

    def unpack(self, code: str):
        return struct.unpack(code, self.bytes(struct.calcsize(code)))[0]

    def u32(self) -> int:
        return self.unpack("<I")

    def u64(self) -> int:
        return self.unpack("<Q")

    def string_length(self) -> int:
        length = self.u64()
        if length > MAX_STRING_BYTES:
            raise corrupt("A GGUF string is larger than the 1 MiB limit.")
        return length

    def string(self) -> str:
        return self.bytes(self.string_length()).decode("utf-8", errors="replace")


def _value(reader: _Reader, value_type: int, depth: int = 0) -> Any:
    """A metadata value; arrays are walked over and summarised."""
    if value_type in _SCALARS:
        name, code = _SCALARS[value_type]
        number = reader.unpack(code)
        return bool(number) if name == "bool" else json_value(number)
    if value_type == _STRING:
        return reader.string()[:MAX_TEXT]
    if value_type == _ARRAY:
        if depth >= MAX_ARRAY_DEPTH:
            raise corrupt("GGUF metadata arrays are nested too deeply.")
        element = reader.u32()
        count = reader.u64()
        if element in _SCALARS:
            name, code = _SCALARS[element]
            reader.skip(count * struct.calcsize(code))
        elif element == _STRING:
            if count > reader.remaining() // 8:
                raise corrupt("A GGUF metadata array is longer than the file.")
            name = "string"
            for _ in range(count):
                reader.skip(reader.string_length())
        elif element == _ARRAY:
            if count > reader.remaining() // 12:
                raise corrupt("A GGUF metadata array is longer than the file.")
            name = "array"
            for _ in range(count):
                _value(reader, _ARRAY, depth + 1)
        else:
            raise corrupt("The GGUF metadata has an unknown value type.")
        return {"type": name, "length": count}
    raise corrupt("The GGUF metadata has an unknown value type.")


def parse(handle, size: int) -> GgufFile:
    reader = _Reader(handle, size)
    handle.seek(0)
    if size < 24 or reader.bytes(4) != b"GGUF":
        raise corrupt("The file is not a GGUF file.")
    version = reader.u32()
    if version not in (2, 3):
        swapped = int.from_bytes(version.to_bytes(4, "little"), "big")
        if swapped in (1, 2, 3):
            raise AdapterError("UNSUPPORTED_FORMAT", "Big-endian GGUF files are not supported.")
        raise AdapterError("UNSUPPORTED_FORMAT", "Only GGUF versions 2 and 3 are supported.")
    tensor_count = reader.u64()
    kv_count = reader.u64()
    if kv_count > MAX_METADATA_READ:
        raise corrupt("The GGUF file declares more than 100,000 metadata entries.")
    if tensor_count > MAX_TENSORS:
        raise corrupt("The GGUF file declares more than 200,000 tensors.")
    # A key/value pair takes at least 13 bytes and a tensor entry at least 24.
    if kv_count * 13 + tensor_count * 24 > reader.remaining():
        raise corrupt("The GGUF counts do not fit in the file.")

    metadata: dict[str, Any] = {}
    special: dict[str, Any] = {}
    for _ in range(kv_count):
        key = reader.string()
        value = _value(reader, reader.u32())
        short = key[:MAX_TEXT]
        if key in ("general.alignment", "general.architecture", "general.name"):
            special[key] = value
        if short in metadata or len(metadata) < MAX_METADATA_RETURNED:
            metadata[short] = value

    alignment = special.get("general.alignment", DEFAULT_ALIGNMENT)
    if (
        isinstance(alignment, bool)
        or not isinstance(alignment, int)
        or not 0 < alignment <= MAX_ALIGNMENT
        or alignment & (alignment - 1)
    ):
        raise corrupt("The GGUF alignment is not a power of two.")

    infos = []
    names: set[str] = set()
    for _ in range(tensor_count):
        name = reader.string()
        dimensions = reader.u32()
        if dimensions > MAX_DIMS:
            raise corrupt("A GGUF tensor has too many dimensions.")
        dims = [reader.u64() for _ in range(dimensions)]
        type_id = reader.u32()
        offset = reader.u64()
        if name in names:
            raise corrupt("The GGUF file lists the same tensor name twice.")
        names.add(name)
        infos.append((name, dims, type_id, offset))

    data_start = (reader.position + alignment - 1) // alignment * alignment
    tensors: list[Tensor] = []
    unknown = 0
    for name, dims, type_id, offset in infos:
        shape = dims[::-1]
        numel = fs.checked_numel(shape)
        ggml = TYPES.get(type_id)
        begin = data_start + offset
        nbytes = None
        if begin > size:
            raise corrupt("A GGUF tensor points outside the file.")
        if ggml is None:
            unknown += 1
        else:
            if dims and dims[0] % ggml.block:
                raise corrupt("A GGUF tensor's rows do not fill whole blocks.")
            if not dims and ggml.block != 1:
                raise corrupt("A GGUF tensor's rows do not fill whole blocks.")
            nbytes = numel // ggml.block * ggml.size
            if begin + nbytes > size:
                raise corrupt("A GGUF tensor's data extends past the end of the file.")
        tensors.append(Tensor(name, type_id, ggml, shape, begin, nbytes))

    architecture = special.get("general.architecture")
    model_name = special.get("general.name")
    return GgufFile(
        size=size,
        version=version,
        alignment=alignment,
        metadata=list(metadata.items()),
        metadata_total=kv_count,
        architecture=architecture if isinstance(architecture, str) else "",
        model_name=model_name[:200] if isinstance(model_name, str) else "",
        tensors=tensors,
        index={t.name: t for t in tensors},
        unknown_types=unknown,
    )
