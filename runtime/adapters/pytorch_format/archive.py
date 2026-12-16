"""The zip archive `torch.save` writes. Only named members are ever read.

Member names are looked up in the archive's own directory and are never turned
into filesystem paths.
"""

import os
import struct
import zipfile
import zlib
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.pytorch_format.pickle_reader import MAX_PICKLE_BYTES

MAX_ENTRIES = 1_000_000
MAX_DIRECTORY_BYTES = 256 * 1024 * 1024
MAX_MEMBER_BYTES = 16 * 1024**3
MAX_RATIO = 1000
RATIO_FLOOR_BYTES = 64 * 1024  # tiny members cannot be bombs
MAX_SKIP_BYTES = 1024**3  # decompressed bytes thrown away while seeking, per open member

LEGACY_MAGIC = b"\x8a\x0al\xfc\x9cF\xf9 j\xa8P\x19"  # pickled 0x1950a86a20f9469cfc6c
LEGACY_MESSAGE = (
    "This is a legacy PyTorch file (from before PyTorch 1.6), which cannot be read without "
    "running its pickle. Re-save it with a current PyTorch, "
    "torch.save(model.state_dict(), ...), or export it to SafeTensors."
)
_LOCAL_HEADER = struct.Struct("<4s5H3I2H")
_ZIP_ERRORS = (zipfile.BadZipFile, zlib.error, EOFError, NotImplementedError, RuntimeError)


def corrupt(reason: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", f"The checkpoint archive is not valid: {reason}.")


def resolve_file(path: str) -> Path:
    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")
    return file


def is_legacy_header(head: bytes) -> bool:
    return head[:1] == b"\x80" and LEGACY_MAGIC in head[:32]


def _check_directory(file) -> None:
    """Bounds the number of entries before `zipfile` builds an object per entry."""
    size = file.seek(0, os.SEEK_END)
    tail_size = min(size, 22 + 65535 + 20)
    file.seek(size - tail_size)
    tail = file.read(tail_size)
    end = tail.rfind(b"PK\x05\x06")
    if end < 0 or len(tail) - end < 22:
        raise corrupt("it has no central directory (the file may be truncated)")
    entries, directory_size = struct.unpack_from("<HI", tail, end + 10)
    locator = end - 20
    if locator >= 0 and tail[locator : locator + 4] == b"PK\x06\x07":
        offset = struct.unpack_from("<Q", tail, locator + 8)[0]
        if offset > size - 56:
            raise corrupt("its zip64 directory is out of range")
        file.seek(offset)
        record = file.read(56)
        if record[:4] != b"PK\x06\x06":
            raise corrupt("its zip64 directory is damaged")
        entries = max(entries, struct.unpack_from("<Q", record, 32)[0])
        directory_size = max(directory_size, struct.unpack_from("<Q", record, 40)[0])
    if entries > MAX_ENTRIES or directory_size > MAX_DIRECTORY_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The checkpoint archive has too many entries.")
    # The directory must hold what it claims: 46 bytes at least per entry.
    if directory_size > size:
        raise corrupt("its directory is larger than the file")
    file.seek(0)


class Archive:
    """An open checkpoint. Use as a context manager."""

    def __init__(self, path: str):
        source = resolve_file(path)
        try:
            self.file = open(source, "rb")
        except OSError as error:
            raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error
        try:
            self._open()
        except BaseException:
            self.file.close()
            raise

    def _open(self) -> None:
        head = self.file.read(64)
        if not head.startswith(b"PK"):
            if is_legacy_header(head):
                raise AdapterError("UNSUPPORTED_FORMAT", LEGACY_MESSAGE)
            raise AdapterError(
                "UNSUPPORTED_FORMAT",
                "This is not a PyTorch zip checkpoint. Legacy and tar formats are not read.",
            )
        _check_directory(self.file)
        try:
            self.zip = zipfile.ZipFile(self.file)
            names = self.zip.namelist()
        except (*_ZIP_ERRORS, ValueError, OSError, struct.error, UnicodeDecodeError) as error:
            raise corrupt("the zip structure is damaged") from error
        self.names = set(names)

        found = sorted(
            {n[: -len("data.pkl")] for n in names if n == "data.pkl" or n.endswith("/data.pkl")},
            key=len,
        )
        found = [p for p in found if p.count("/") <= 1]
        if not found:
            raise AdapterError(
                "UNSUPPORTED_FORMAT",
                "This zip file has no data.pkl, so it is not a PyTorch checkpoint.",
            )
        if len(found) > 1:
            raise corrupt("it holds more than one data.pkl")
        self.prefix = found[0]
        self.archive_name = self.prefix.rstrip("/")
        self.torchscript = self.has("constants.pkl") or any(
            n.startswith(self.prefix + "code/") for n in names
        )
        self.byte_order = "little"
        if self.has("byteorder"):
            order = self.read_member("byteorder", 16).strip()
            if order not in (b"little", b"big"):
                raise corrupt("its byte order is unknown")
            self.byte_order = order.decode()

    def close(self) -> None:
        self.file.close()

    def __enter__(self):
        return self

    def __exit__(self, *_) -> None:
        self.close()

    def has(self, name: str) -> bool:
        return self.prefix + name in self.names

    def _info(self, name: str) -> zipfile.ZipInfo:
        try:
            info = self.zip.getinfo(self.prefix + name)
        except KeyError as error:
            raise corrupt("a member it refers to is missing") from error
        if info.flag_bits & 0x1:
            raise corrupt("a member is encrypted")
        if info.file_size > MAX_MEMBER_BYTES:
            raise AdapterError("RESOURCE_EXHAUSTED", "A member of the checkpoint is too large.")
        if info.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
            raise corrupt("a member uses an unsupported compression")
        return info

    def read_member(self, name: str, limit: int) -> bytes:
        """A whole small (non-tensor) member, bounded in size and compression ratio."""
        info = self._info(name)
        if info.file_size > limit:
            raise AdapterError("RESOURCE_EXHAUSTED", "A member of the checkpoint is too large.")
        if info.file_size > RATIO_FLOOR_BYTES and info.file_size > MAX_RATIO * max(
            info.compress_size, 1
        ):
            raise corrupt("a member is compressed implausibly well")
        try:
            with self.zip.open(info) as stream:
                data = stream.read(limit + 1)
        except (*_ZIP_ERRORS, OSError, ValueError) as error:
            raise corrupt("a member could not be read") from error
        if len(data) != info.file_size or len(data) > limit:
            raise corrupt("a member has the wrong size")
        return data

    def read_pickle_bytes(self, name: str) -> bytes:
        return self.read_member(name, MAX_PICKLE_BYTES)

    def storage_size(self, key: str) -> int | None:
        name = f"{self.prefix}data/{key}"
        return self.zip.getinfo(name).file_size if name in self.names else None

    def open_storage(self, key: str) -> "Storage":
        return Storage(self, self._info(f"data/{key}"))


class Storage:
    """Random access to one tensor storage without loading it whole.

    Stored members (what torch writes) are read straight from the file. Deflated
    members are streamed forward, restarting to go backwards, within a budget.
    """

    def __init__(self, archive: Archive, info: zipfile.ZipInfo):
        self.archive = archive
        self.info = info
        self.size = info.file_size
        self.stored = info.compress_type == zipfile.ZIP_STORED
        self._stream = None
        self._cursor = 0
        self._skipped = 0
        if self.stored:
            self._start = self._data_offset()

    def _data_offset(self) -> int:
        file = self.archive.file
        file.seek(self.info.header_offset)
        header = file.read(_LOCAL_HEADER.size)
        if len(header) != _LOCAL_HEADER.size or header[:4] != b"PK\x03\x04":
            raise corrupt("a member header is damaged")
        fields = _LOCAL_HEADER.unpack(header)
        start = self.info.header_offset + _LOCAL_HEADER.size + fields[-2] + fields[-1]
        if start + self.size > file.seek(0, os.SEEK_END):
            raise corrupt("a tensor is cut off")
        return start

    def read(self, offset: int, count: int) -> bytes:
        if offset < 0 or count < 0 or offset + count > self.size:
            raise corrupt("a tensor extends past its storage")
        if self.stored:
            file = self.archive.file
            file.seek(self._start + offset)
            data = file.read(count)
        else:
            data = self._read_deflated(offset, count)
        if len(data) != count:
            raise corrupt("a tensor is cut off")
        return data

    def _read_deflated(self, offset: int, count: int) -> bytes:
        try:
            if self._stream is None or offset < self._cursor:
                self._stream = self.archive.zip.open(self.info)
                self._cursor = 0
            while self._cursor < offset:
                step = min(offset - self._cursor, 1 << 20)
                skipped = len(self._stream.read(step))
                if not skipped:
                    raise corrupt("a tensor is cut off")
                self._cursor += skipped
                self._skipped += skipped
                if self._skipped > MAX_SKIP_BYTES:
                    raise AdapterError(
                        "RESOURCE_EXHAUSTED",
                        "This tensor is compressed; reading this part of it would take too long.",
                    )
            data = self._stream.read(count)
        except AdapterError:
            raise
        except (*_ZIP_ERRORS, OSError, ValueError) as error:
            raise corrupt("a tensor could not be decompressed") from error
        self._cursor += len(data)
        return data
