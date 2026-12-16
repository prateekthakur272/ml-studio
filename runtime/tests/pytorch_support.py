"""Hand-assembled pickles and checkpoints for the PyTorch adapter tests."""

import hashlib
import io
import struct
import zipfile
from pathlib import Path

import numpy as np

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "formats" / "pytorch"


def hashes(folder: Path) -> dict[str, str]:
    return {
        str(p.relative_to(folder)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in sorted(folder.rglob("*"))
        if p.is_file()
    }


def proto(body: bytes, version: int = 2) -> bytes:
    return b"\x80" + bytes([version]) + body + b"."


def text(value: str) -> bytes:
    raw = value.encode()
    return b"X" + struct.pack("<I", len(raw)) + raw


def integer(value: int) -> bytes:
    return b"\x8a\x08" + struct.pack("<q", value)


def glob(module: str, name: str) -> bytes:
    return b"c" + module.encode() + b"\n" + name.encode() + b"\n"


def tup(*items: bytes) -> bytes:
    return b"(" + b"".join(items) + b"t"


def ints(values) -> bytes:
    return tup(*(integer(v) for v in values))


def empty_ordered_dict() -> bytes:
    return glob("collections", "OrderedDict") + b")R"


def persistent(storage="FloatStorage", key="0", numel=4) -> bytes:
    return (
        tup(text("storage"), glob("torch", storage), text(key), text("cpu"), integer(numel)) + b"Q"
    )


def tensor(shape, stride, offset=0, storage="FloatStorage", key="0", numel=4) -> bytes:
    args = tup(
        persistent(storage, key, numel),
        integer(offset),
        ints(shape),
        ints(stride),
        b"\x89",
        empty_ordered_dict(),
    )
    return glob("torch._utils", "_rebuild_tensor_v2") + args + b"R"


def state_dict(**entries: bytes) -> bytes:
    pairs = b"".join(text(name) + value for name, value in entries.items())
    return proto(b"}(" + pairs + b"u")


def zipped(members: dict[str, bytes], compression=zipfile.ZIP_STORED) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression) as archive:
        for name, data in members.items():
            archive.writestr(name, data)
    return buffer.getvalue()


def checkpoint(path: Path, pickle: bytes, storages=None, extra=None, **options) -> str:
    members = {"m/data.pkl": pickle}
    for key, data in (storages or {}).items():
        members[f"m/data/{key}"] = data.tobytes() if isinstance(data, np.ndarray) else data
    for name, data in (extra or {}).items():
        members[f"m/{name}"] = data
    path.write_bytes(zipped(members, **options))
    return str(path)


def recompressed(source: Path, target: Path) -> str:
    """The same archive with every member deflated."""
    with zipfile.ZipFile(source) as archive:
        members = {i.filename: archive.read(i) for i in archive.infolist()}
    target.write_bytes(zipped(members, zipfile.ZIP_DEFLATED))
    return str(target)
