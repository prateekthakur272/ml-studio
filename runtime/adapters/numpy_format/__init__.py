"""NumPy adapter for .npy and .npz.

The .npy header is parsed by hand and values are read with seeks. Pickled
(object) arrays are refused and `numpy.load` is never used, so no pickle can
ever run. An .npz is read with `zipfile`, one named member at a time, under the
zip safety limits of docs/architecture/formats.md.
"""

import re
import struct
import zipfile
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any, BinaryIO

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import tensor_record

MAGIC = b"\x93NUMPY"
MAX_HEADER_BYTES = 1024 * 1024
MAX_ZIP_ENTRIES = 1_000_000
MAX_CENTRAL_DIRECTORY = 256 * 1024 * 1024
MAX_MEMBER_BYTES = 16 * 1024**3
MAX_COMPRESSED_SEEK_BYTES = 4 * 1024**3
MAX_MEMBER_NAMES = 1000

_DESCR = re.compile(r"""'descr'\s*:\s*(?:'([^']*)'|"([^"]*)")""")
_DESCR_ANY = re.compile(r"""'descr'\s*:\s*(\S)""")
_FORTRAN = re.compile(r"""'fortran_order'\s*:\s*(True|False)""")
_SHAPE = re.compile(r"""'shape'\s*:\s*\(([^)]*)\)""")
_DTYPE = re.compile(r"^([<>|=]?)([A-Za-z])(\d*)$")

_NAMES = {
    ("f", 2): "float16",
    ("f", 4): "float32",
    ("f", 8): "float64",
    ("i", 1): "int8",
    ("i", 2): "int16",
    ("i", 4): "int32",
    ("i", 8): "int64",
    ("u", 1): "uint8",
    ("u", 2): "uint16",
    ("u", 4): "uint32",
    ("u", 8): "uint64",
    ("b", 1): "bool",
    ("c", 8): "complex64",
    ("c", 16): "complex128",
}


@dataclass(frozen=True)
class Array:
    name: str
    dtype: str
    source_dtype: str
    shape: list[int]
    fortran: bool
    byteorder: str
    data_offset: int
    nbytes: int
    member: str | None = None
    compressed: bool = False
    stored_size: int = 0


@dataclass(frozen=True)
class Listing:
    size: int
    kind: str  # "npy" | "npz"
    arrays: list[Array]
    skipped: int
    version: str = ""


_CACHE = fs.SmallCache()


def _corrupt(message: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", message)


def parse_npy_header(stream: BinaryIO, length: int, name: str) -> Array:
    """Parses the header of an .npy stream of `length` bytes."""
    magic = stream.read(8)
    if len(magic) != 8 or magic[:6] != MAGIC:
        raise _corrupt("The file is not a valid NumPy array.")
    major, minor = magic[6], magic[7]
    if (major, minor) == (1, 0):
        field, encoding = 2, "latin-1"
    elif (major, minor) in ((2, 0), (3, 0)):
        field, encoding = 4, "latin-1" if major == 2 else "utf-8"
    else:
        raise AdapterError("UNSUPPORTED_FORMAT", "This NumPy file version is not supported.")
    raw_length = stream.read(field)
    if len(raw_length) != field:
        raise _corrupt("The NumPy header is truncated.")
    header_length = struct.unpack("<H" if field == 2 else "<I", raw_length)[0]
    if header_length > MAX_HEADER_BYTES:
        raise _corrupt("The NumPy header is larger than the 1 MiB limit.")
    raw = stream.read(header_length)
    if len(raw) != header_length:
        raise _corrupt("The NumPy header is truncated.")
    try:
        text = raw.decode(encoding)
    except UnicodeDecodeError as error:
        raise _corrupt("The NumPy header is not valid text.") from error

    descr = _DESCR.search(text)
    if descr is None:
        any_descr = _DESCR_ANY.search(text)
        if any_descr is not None and any_descr.group(1) in "[(":
            raise AdapterError("UNSUPPORTED_FORMAT", "Structured NumPy arrays are not supported.")
        raise _corrupt("The NumPy header has no data type.")
    source = descr.group(1) if descr.group(1) is not None else descr.group(2)
    fortran = _FORTRAN.search(text)
    shape_match = _SHAPE.search(text)
    if fortran is None or shape_match is None:
        raise _corrupt("The NumPy header is incomplete.")
    shape = _shape(shape_match.group(1))
    match = _DTYPE.match(source)
    if match is None:
        raise AdapterError("UNSUPPORTED_FORMAT", "This NumPy data type is not supported.")
    order, kind, digits = match.groups()
    if kind == "O":
        raise _corrupt("This array contains Python objects, which are never loaded.")
    size = int(digits) if digits else 0
    canonical = _NAMES.get((kind, size))
    if canonical is None:
        raise AdapterError("UNSUPPORTED_FORMAT", "This NumPy data type is not supported.")
    if kind in "fiucb" and canonical in ("float16", "int8", "uint8", "bool"):
        pass
    numel = fs.checked_numel(shape)
    nbytes = numel * fs.itemsize_of(canonical)
    data_offset = len(magic) + field + header_length
    if data_offset + nbytes > length:
        raise _corrupt("The file ends before the array data it describes.")
    return Array(
        name=name,
        dtype=canonical,
        source_dtype=source,
        shape=shape,
        fortran=fortran.group(1) == "True",
        byteorder=">" if order == ">" else "<",
        data_offset=data_offset,
        nbytes=nbytes,
    )


def _shape(text: str) -> list[int]:
    parts = [p.strip() for p in text.split(",")]
    if parts and parts[-1] == "":
        parts.pop()
    shape = []
    for part in parts:
        if not part.isdigit() or len(part) > 19:
            raise _corrupt("The NumPy header has an invalid shape.")
        shape.append(int(part))
    return shape


def _zip_entry_limit(path: str, size: int) -> None:
    """Refuses an archive with too many entries before `zipfile` reads its
    central directory into memory."""
    with open(path, "rb") as handle:
        tail_length = min(size, 22 + 65535)
        handle.seek(size - tail_length)
        tail = handle.read(tail_length)
        position = tail.rfind(b"PK\x05\x06")
        if position < 0 or len(tail) - position < 22:
            raise _corrupt("The archive is not a readable NumPy file.")
        entries, directory_size = struct.unpack("<HI", tail[position + 10 : position + 16])
        if entries == 0xFFFF or directory_size == 0xFFFFFFFF:
            locator = tail[position - 20 : position]
            if len(locator) == 20 and locator[:4] == b"PK\x06\x07":
                (record,) = struct.unpack("<Q", locator[8:16])
                if record + 56 <= size:
                    handle.seek(record)
                    block = handle.read(56)
                    if block[:4] == b"PK\x06\x06":
                        (entries,) = struct.unpack("<Q", block[32:40])
                        (directory_size,) = struct.unpack("<Q", block[40:48])
    if entries > MAX_ZIP_ENTRIES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The archive has too many entries.")
    if directory_size > MAX_CENTRAL_DIRECTORY:
        raise AdapterError("RESOURCE_EXHAUSTED", "The archive directory is too large.")


def _list_npz(path: str, size: int) -> Listing:
    _zip_entry_limit(path, size)
    try:
        archive = zipfile.ZipFile(path)
    except (zipfile.BadZipFile, OSError, ValueError, EOFError, NotImplementedError) as error:
        raise _corrupt("The archive is not a readable NumPy file.") from error
    arrays: list[Array] = []
    skipped = 0
    seen: set[str] = set()
    with archive:
        for info in archive.infolist():
            if not info.filename.endswith(".npy"):
                skipped += 1
                continue
            if info.flag_bits & 0x1:
                raise AdapterError("UNSUPPORTED_FORMAT", "Encrypted archives are not supported.")
            if info.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
                raise AdapterError(
                    "UNSUPPORTED_FORMAT", "This archive compression is not supported."
                )
            if info.file_size > MAX_MEMBER_BYTES:
                raise AdapterError("RESOURCE_EXHAUSTED", "An array in the archive is over 16 GiB.")
            name = info.filename[: -len(".npy")]
            if name in seen:
                raise _corrupt("The archive lists the same array twice.")
            seen.add(name)
            try:
                with archive.open(info) as stream:
                    header = parse_npy_header(stream, info.file_size, name)
            except (zipfile.BadZipFile, OSError, EOFError, ValueError, zlib.error) as error:
                raise _corrupt("An array in the archive is unreadable.") from error
            arrays.append(
                Array(
                    **{
                        **header.__dict__,
                        "member": info.filename,
                        "compressed": info.compress_type != zipfile.ZIP_STORED,
                        "stored_size": info.file_size,
                    }
                )
            )
    return Listing(size, "npz", arrays, skipped)


def _list_npy(path: str) -> Listing:
    handle, size = fs.open_file(path)
    with handle:
        array = parse_npy_header(handle, size, Path(path).stem)
    return Listing(size, "npy", [array], 0)


def _listing(path: str) -> Listing:
    key = fs.file_key(path)

    def build() -> Listing:
        size = key[2]
        head = fs.sniff_bytes(path, 8)
        if head[:6] == MAGIC:
            return _list_npy(path)
        if head[:4] == b"PK\x03\x04":
            return _list_npz(path, size)
        raise AdapterError("UNSUPPORTED_FORMAT", "The file is not a NumPy array or archive.")

    return _CACHE.get(key, build)


class NumpyAdapter:
    id = "numpy"
    display_name = "NumPy arrays"
    extensions = (".npy", ".npz")
    supports_inference = False

    def available(self) -> tuple[bool, str | None]:
        try:
            import numpy  # noqa: F401
        except ImportError:
            return False, "The 'numpy' package is not installed."
        return True, None

    def sniff(self, path: str) -> bool:
        data = fs.sniff_bytes(path)
        if data[:6] == MAGIC:
            return True
        if data[:4] == b"PK\x03\x04" and len(data) >= 30:
            name_length = struct.unpack("<H", data[26:28])[0]
            name = data[30 : 30 + name_length]
            return name.endswith(b".npy")
        return False

    def inspect(self, path: str) -> dict[str, Any]:
        listing = _listing(path)
        return fs.weights_inspect(
            format_id=self.id,
            name=Path(path).stem,
            size=listing.size,
            warnings=self._warnings(listing),
        )

    @staticmethod
    def _warnings(listing: Listing) -> list[str]:
        if listing.skipped:
            return [f"{listing.skipped} archive entries that are not arrays were ignored."]
        return []

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        listing = _listing(path)
        tensors = [
            tensor_record(a.name, a.shape, a.dtype, a.source_dtype, a.nbytes)
            for a in listing.arrays
        ]
        details: dict[str, Any] = {"kind": listing.kind}
        if listing.kind == "npz":
            details["members"] = [a.name for a in listing.arrays[:MAX_MEMBER_NAMES]]
        ir = fs.weights_only_ir(
            name=Path(path).stem,
            source_format=self.id,
            tensors=tensors,
            warnings=self._warnings(listing),
            format_details=details,
        )
        return ir, listing.size

    def _find(self, path: str, name: str) -> tuple[Listing, Array]:
        listing = _listing(path)
        for array in listing.arrays:
            if array.name == name:
                return listing, array
        raise fs.not_found_tensor()

    def _with_stream(self, path: str, listing: Listing, array: Array, use):
        if listing.kind == "npy":
            handle, _ = fs.open_file(path)
            with handle:
                return use(handle)
        if array.compressed and array.stored_size > MAX_COMPRESSED_SEEK_BYTES:
            raise AdapterError(
                "INVALID_REQUEST", "Values of a compressed array over 4 GiB cannot be read."
            )
        try:
            with zipfile.ZipFile(path) as archive, archive.open(array.member) as stream:
                return use(stream)
        except (
            zipfile.BadZipFile,
            zlib.error,
            EOFError,
            OSError,
            KeyError,
            ValueError,
            NotImplementedError,
        ) as error:
            raise _corrupt("An array in the archive is unreadable.") from error

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        listing, array = self._find(path, name)
        if array.dtype in fs.OPAQUE_DTYPES:
            raise AdapterError("INVALID_REQUEST", f"values for {array.dtype} are not supported")
        return self._with_stream(
            path,
            listing,
            array,
            lambda s: fs.region_slice(
                s,
                array.data_offset,
                array.shape,
                array.dtype,
                starts,
                lengths,
                array.byteorder,
                fortran=array.fortran,
            ),
        )

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict[str, Any]:
        listing, array = self._find(path, name)
        return self._with_stream(
            path,
            listing,
            array,
            lambda s: fs.region_stats(
                s, array.data_offset, array.shape, array.dtype, array.byteorder, is_active
            ),
        )


ADAPTER = NumpyAdapter()
