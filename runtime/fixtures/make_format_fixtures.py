"""Writes the tiny model-format fixtures in fixtures/formats/ (CC0 1.0).

Run with `runtime/.venv/bin/python runtime/fixtures/make_format_fixtures.py`. Every file
is generated here from made-up values with the standard library alone: no
third-party model or data. The builders are also imported by the tests. The
output is deterministic.
"""

import io
import json
import pickle
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "formats"
ZIP_DATE = (2020, 1, 1, 0, 0, 0)


# -- SafeTensors -------------------------------------------------------------


def safetensors_bytes(tensors, metadata=None) -> bytes:
    """`tensors` is a list of (name, dtype, shape, raw bytes)."""
    header: dict = {}
    if metadata is not None:
        header["__metadata__"] = metadata
    data = b""
    for name, dtype, shape, raw in tensors:
        header[name] = {
            "dtype": dtype,
            "shape": shape,
            "data_offsets": [len(data), len(data) + len(raw)],
        }
        data += raw
    return safetensors_raw(json.dumps(header, separators=(",", ":")).encode(), data)


def safetensors_raw(header: bytes, data: bytes) -> bytes:
    header += b" " * (-len(header) % 8)
    return struct.pack("<Q", len(header)) + header + data


def sample_tensors():
    return [
        ("encoder.weight", "F32", [3, 4], struct.pack("<12f", *[i * 0.5 for i in range(12)])),
        ("encoder.bias", "F16", [2, 3], struct.pack("<6e", 1.0, -2.0, 0.5, 0.0, 4.0, -0.25)),
        # bfloat16 1.0, -2.0, 0.5, +inf
        ("head.weight", "BF16", [4], struct.pack("<4H", 0x3F80, 0xC000, 0x3F00, 0x7F80)),
        ("head.ids", "I64", [2, 2], struct.pack("<4q", 1, -2, 2**62, 0)),
    ]


def safetensors_files() -> dict[str, bytes]:
    good = safetensors_bytes(sample_tensors(), {"format": "pt", "author": "fixture"})

    def entry(begin, end, shape=(2,)):
        return {"dtype": "F32", "shape": list(shape), "data_offsets": [begin, end]}

    def with_header(header, data_length=16):
        return safetensors_raw(json.dumps(header).encode(), bytes(data_length))

    return {
        "weights.safetensors": good,
        "bad_header_too_large.safetensors": struct.pack("<Q", 200 * 1024 * 1024) + b"{}",
        "bad_json.safetensors": safetensors_raw(b'{"a": ', bytes(8)),
        "bad_overlap.safetensors": with_header({"a": entry(0, 8), "b": entry(4, 12)}, 12),
        "bad_out_of_range.safetensors": with_header({"a": entry(0, 8), "b": entry(8, 80, (18,))}),
        "bad_byte_size.safetensors": with_header({"a": entry(0, 16, (3,))}),
        "truncated.safetensors": good[:-10],
    }


# -- NumPy -------------------------------------------------------------------


def npy_bytes(descr: str, shape, data: bytes, fortran=False, version=(1, 0)) -> bytes:
    header = f"{{'descr': '{descr}', 'fortran_order': {fortran}, 'shape': {tuple(shape)}, }}"
    field = "<H" if version == (1, 0) else "<I"
    prefix = 8 + struct.calcsize(field)
    header += " " * (-(prefix + len(header) + 1) % 64) + "\n"
    raw = header.encode("latin-1" if version != (3, 0) else "utf-8")
    return b"\x93NUMPY" + bytes(version) + struct.pack(field, len(raw)) + raw + data


def object_npy_bytes() -> bytes:
    """An object array: its data is a pickle, which must never be loaded."""
    return npy_bytes("|O", (2,), pickle.dumps(["not", "loaded"], protocol=4))


def zip_bytes(members, compression=zipfile.ZIP_STORED) -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, data in members:
            info = zipfile.ZipInfo(name, ZIP_DATE)
            info.compress_type = compression
            # The same bytes on every system: the archive's "made on" mark otherwise follows the OS.
            info.create_system = 3
            archive.writestr(info, data)
    return buffer.getvalue()


def numpy_files() -> dict[str, bytes]:
    floats = npy_bytes("<f4", (2, 3), struct.pack("<6f", 0, 1, 2, 3, 4, 5))
    ints = npy_bytes("<i8", (3,), struct.pack("<3q", -1, 0, 2**53 + 1))
    # [[0, 1, 2], [3, 4, 5]] stored column by column, big-endian.
    fortran = npy_bytes(">i2", (2, 3), struct.pack(">6h", 0, 3, 1, 4, 2, 5), True, (2, 0))
    return {
        "matrix.npy": floats,
        "fortran_bigendian.npy": fortran,
        "arrays.npz": zip_bytes([("weights.npy", floats), ("ids.npy", ints)]),
        "compressed.npz": zip_bytes(
            [("weights.npy", floats), ("layer/ids.npy", ints)], zipfile.ZIP_DEFLATED
        ),
        "object_array.npy": object_npy_bytes(),
        "pickled_member.npz": zip_bytes(
            [("weights.npy", floats), ("objects.npy", object_npy_bytes())]
        ),
    }


# -- GGUF --------------------------------------------------------------------

U8, I8, U16, I16, U32, I32, F32, BOOL, STRING, ARRAY, U64, I64, F64 = range(13)
_CODES = {U8: "<B", I8: "<b", U16: "<H", I16: "<h", U32: "<I", I32: "<i", F32: "<f"}
_CODES |= {BOOL: "<?", U64: "<Q", I64: "<q", F64: "<d"}
T_F32, T_F16, T_Q4_0, T_Q8_0, T_BF16 = 0, 1, 2, 8, 30


def gguf_string(text: str) -> bytes:
    raw = text.encode()
    return struct.pack("<Q", len(raw)) + raw


def gguf_value(kind: int, value) -> bytes:
    if kind == STRING:
        return gguf_string(value)
    if kind == ARRAY:
        element, items = value
        head = struct.pack("<IQ", element, len(items))
        return head + b"".join(gguf_value(element, item) for item in items)
    return struct.pack(_CODES[kind], value)


def gguf_bytes(metadata, tensors, version=3, alignment=32) -> bytes:
    """`metadata` is (key, type, value); `tensors` is (name, dims in ggml order,
    ggml type, data)."""
    out = b"GGUF" + struct.pack("<IQQ", version, len(tensors), len(metadata))
    for key, kind, value in metadata:
        out += gguf_string(key) + struct.pack("<I", kind) + gguf_value(kind, value)
    offset = 0
    blobs = b""
    for name, dims, type_id, data in tensors:
        out += gguf_string(name) + struct.pack("<I", len(dims))
        out += struct.pack(f"<{len(dims)}Q", *dims) + struct.pack("<IQ", type_id, offset)
        padded = data + bytes(-len(data) % alignment)
        blobs += padded
        offset += len(padded)
    return out + bytes(-len(out) % alignment) + blobs


def sample_metadata():
    return [
        ("general.architecture", STRING, "llama"),
        ("general.name", STRING, "tiny-fixture"),
        ("general.alignment", U32, 32),
        ("test.uint8", U8, 200),
        ("test.int8", I8, -100),
        ("test.uint16", U16, 60000),
        ("test.int16", I16, -30000),
        ("test.int32", I32, -5),
        ("test.float32", F32, 0.5),
        ("test.bool", BOOL, True),
        ("test.uint64", U64, 2**63),
        ("test.int64", I64, -(2**62)),
        ("test.float64", F64, 0.1),
        ("test.nan", F32, float("nan")),
        ("test.long_string", STRING, "x" * 900),
        ("tokenizer.ggml.tokens", ARRAY, (STRING, ["a", "b", "c"])),
        ("test.scores", ARRAY, (F32, [1.0, 2.0])),
        ("test.nested", ARRAY, (ARRAY, [(U8, [1, 2]), (U8, [3])])),
    ]


def q8_0_block(scale: float, values) -> bytes:
    return struct.pack("<e32b", scale, *values)


def q4_0_block(scale: float, nibbles) -> bytes:
    """`nibbles` are 32 values 0..15; value = (nibble - 8) * scale."""
    packed = bytes(nibbles[i] | (nibbles[i + 16] << 4) for i in range(16))
    return struct.pack("<e", scale) + packed


def sample_gguf_tensors():
    return [
        # dims are in ggml order: the first is the row length.
        ("token_embd.weight", [3, 2], T_F32, struct.pack("<6f", 0, 1, 2, 3, 4, 5)),
        ("blk.0.norm.weight", [4], T_F16, struct.pack("<4e", 1.0, -1.0, 0.5, 2.0)),
        (
            "blk.0.attn.weight",
            [64],
            T_Q8_0,
            q8_0_block(0.5, range(-16, 16)) + q8_0_block(2.0, range(32)),
        ),
        (
            "blk.0.ffn.weight",
            [32, 2],
            T_Q4_0,
            q4_0_block(1.0, [i % 16 for i in range(32)]) + q4_0_block(0.25, [8] * 16 + [15] * 16),
        ),
    ]


def gguf_files() -> dict[str, bytes]:
    good = gguf_bytes(sample_metadata(), sample_gguf_tensors())
    one = [("a", [4], T_F32, struct.pack("<4f", 1, 2, 3, 4))]
    past_end = bytearray(gguf_bytes([], one))
    # The tensor offset is the u64 that ends the only tensor entry.
    entry_end = 24 + len(gguf_string("a")) + 4 + 8 + 4 + 8
    past_end[entry_end - 8 : entry_end] = struct.pack("<Q", 1 << 40)
    big_endian = b"GGUF" + struct.pack(">IQQ", 3, 0, 0)
    return {
        "tiny.gguf": good,
        "bad_offset.gguf": bytes(past_end),
        "bad_metadata_count.gguf": b"GGUF" + struct.pack("<IQQ", 3, 0, 1 << 60),
        "bad_big_endian.gguf": big_endian,
        "bad_magic.gguf": b"GGUX" + good[4:],
    }


FAMILIES = {"safetensors": safetensors_files, "numpy": numpy_files, "gguf": gguf_files}


def main() -> None:
    for folder, build in FAMILIES.items():
        target = ROOT / folder
        target.mkdir(parents=True, exist_ok=True)
        for name, data in build().items():
            (target / name).write_bytes(data)
            print(f"{folder}/{name}: {len(data)} bytes")


if __name__ == "__main__":
    main()
