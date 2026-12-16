import struct
import zipfile

import numpy as np
import pytest
from format_fixtures import FORMATS, coded, fuzz, make, write

from adapters import numpy_format
from adapters.numpy_format import ADAPTER

NUMPY = FORMATS / "numpy"


def path_of(name: str) -> str:
    return str(NUMPY / name)


def test_committed_fixtures_match_the_generator():
    for name, data in make.numpy_files().items():
        assert (NUMPY / name).read_bytes() == data


def test_npy_inspect_ir_and_values():
    path = path_of("matrix.npy")
    assert ADAPTER.sniff(path)
    info = ADAPTER.inspect(path)
    assert info["format"] == "numpy" and info["artifact_kind"] == "weights_only"
    ir, _ = ADAPTER.convert(path)
    [tensor] = ir["model"]["graphs"][0]["initializers"]
    assert tensor["name"] == "matrix" and tensor["shape"] == [2, 3]
    assert tensor["dtype"] == "float32" and tensor["source_dtype"] == "<f4"
    assert tensor["byte_size"] == 24
    assert ADAPTER.read_tensor_slice(path, "matrix", [1, 0], [1, 3])["values"] == [3.0, 4.0, 5.0]
    assert ADAPTER.tensor_stats(path, "matrix")["mean"] == 2.5


def test_fortran_order_and_big_endian():
    path = path_of("fortran_bigendian.npy")
    name = "fortran_bigendian"
    assert ADAPTER.read_tensor_slice(path, name, [], [])["values"] == [0, 1, 2, 3, 4, 5]
    assert ADAPTER.read_tensor_slice(path, name, [0, 1], [2, 2])["values"] == [1, 2, 4, 5]
    assert ADAPTER.tensor_stats(path, name)["max"] == 5


@pytest.mark.parametrize("archive", ["arrays.npz", "compressed.npz"])
def test_npz(archive):
    path = path_of(archive)
    assert ADAPTER.sniff(path)
    ir, _ = ADAPTER.convert(path)
    tensors = ir["model"]["graphs"][0]["initializers"]
    ids = tensors[1]["name"]
    assert tensors[0]["name"] == "weights" and ids.endswith("ids")
    assert ir["model"]["format_details"]["members"] == ["weights", ids]
    assert ADAPTER.read_tensor_slice(path, ids, [1], [2])["values"] == [0, 2**53 + 1]
    assert ADAPTER.read_tensor_slice(path, "weights", [1, 2], [1, 1])["values"] == [5.0]
    assert ADAPTER.tensor_stats(path, "weights")["max"] == 5.0
    coded(lambda: ADAPTER.read_tensor_slice(path, "nope", [], []), "INVALID_REQUEST", "not found")


def test_agrees_with_numpy(tmp_path):
    rng = np.random.default_rng(3)
    arrays = {
        "a": rng.standard_normal((3, 4, 5)).astype(">f8"),
        "b": np.asfortranarray(rng.integers(-100, 100, (6, 7), dtype="<i2")),
        "c": np.array(True),
        "d": np.zeros((0, 4), dtype=np.uint8),
        "e": rng.standard_normal(9).astype(np.float16),
    }
    path = str(tmp_path / "m.npz")
    np.savez_compressed(path, **arrays)
    for name, expected in arrays.items():
        result = ADAPTER.read_tensor_slice(path, name, [], [])
        assert result["values"] == expected.reshape(-1).tolist(), name
        assert result["shape"] == list(expected.shape)
    got = ADAPTER.read_tensor_slice(path, "b", [2, 3], [3, 2])["values"]
    assert got == arrays["b"][2:5, 3:5].reshape(-1).tolist()


@pytest.mark.parametrize("name", ["object_array.npy", "pickled_member.npz"])
def test_python_objects_are_refused(name, monkeypatch):
    import pickle

    def forbidden(*_args, **_kwargs):
        raise AssertionError("nothing may be unpickled")

    for target in ("load", "loads", "Unpickler"):
        monkeypatch.setattr(pickle, target, forbidden)
    for call in (ADAPTER.inspect, ADAPTER.convert):
        coded(lambda c=call: c(path_of(name)), "ARTIFACT_CORRUPT", "contains Python objects")


@pytest.mark.parametrize(
    ("data", "code"),
    [
        (make.npy_bytes("<U4", (1,), bytes(16)), "UNSUPPORTED_FORMAT"),
        (make.npy_bytes("<f4", (1 << 62, 8), b""), "ARTIFACT_CORRUPT"),
        (make.npy_bytes("<f4", (5,), bytes(4)), "ARTIFACT_CORRUPT"),
        (b"\x93NUMPY\x02\x00" + struct.pack("<I", 2**31), "ARTIFACT_CORRUPT"),
        (b"\x93NUMPY\x09\x00\x10\x00", "UNSUPPORTED_FORMAT"),
    ],
)
def test_bad_headers(tmp_path, data, code):
    path = write(tmp_path, "bad.npy", data)
    coded(lambda: ADAPTER.inspect(path), code)


def test_structured_dtype_is_refused(tmp_path):
    path = str(tmp_path / "s.npy")
    np.save(path, np.zeros(2, dtype=[("x", "<f4")]))
    coded(lambda: ADAPTER.inspect(path), "UNSUPPORTED_FORMAT", "Structured")


def test_zip_limits(tmp_path, monkeypatch):
    monkeypatch.setattr(numpy_format, "MAX_ZIP_ENTRIES", 1)
    path = write(tmp_path, "many.npz", make.numpy_files()["arrays.npz"])
    coded(lambda: ADAPTER.inspect(path), "RESOURCE_EXHAUSTED", "entries")
    monkeypatch.undo()
    monkeypatch.setattr(numpy_format, "MAX_MEMBER_BYTES", 8)
    path = write(tmp_path, "large.npz", make.numpy_files()["arrays.npz"])
    coded(lambda: ADAPTER.inspect(path), "RESOURCE_EXHAUSTED")
    monkeypatch.undo()
    other = write(
        tmp_path,
        "bz.npz",
        make.zip_bytes([("a.npy", make.numpy_files()["matrix.npy"])], zipfile.ZIP_BZIP2),
    )
    coded(lambda: ADAPTER.inspect(other), "UNSUPPORTED_FORMAT", "compression")


def test_other_members_are_ignored(tmp_path):
    data = make.zip_bytes([("a.npy", make.numpy_files()["matrix.npy"]), ("notes.txt", b"hi")])
    path = write(tmp_path, "n.npz", data)
    assert "1 archive entries" in ADAPTER.inspect(path)["warnings"][0]


@pytest.mark.parametrize("name", ["matrix.npy", "arrays.npz", "compressed.npz"])
def test_fuzz(tmp_path, name):
    suffix = "." + name.rsplit(".", 1)[1]
    assert fuzz(ADAPTER, make.numpy_files()[name], tmp_path, suffix, rounds=300) > 20
