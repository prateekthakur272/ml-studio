import hashlib
import json
import struct

import numpy as np
import pytest
from format_fixtures import FORMATS, coded, fuzz, make, write

from adapters import format_support
from adapters.safetensors_format import ADAPTER

GOOD = str(FORMATS / "safetensors" / "weights.safetensors")


def test_committed_fixtures_match_the_generator():
    for name, data in make.safetensors_files().items():
        assert (FORMATS / "safetensors" / name).read_bytes() == data


def test_inspect_and_ir():
    assert ADAPTER.sniff(GOOD)
    info = ADAPTER.inspect(GOOD)
    assert info["format"] == "safetensors" and info["artifact_kind"] == "weights_only"
    assert info["node_count"] == 0 and info["support_level"] == "full"
    ir, size = ADAPTER.convert(GOOD)
    assert size == info["size_bytes"]
    model = ir["model"]
    assert ir["schema_version"] == "1.1" and model["source_format"] == "safetensors"
    assert model["format_details"]["metadata"] == {"format": "pt", "author": "fixture"}
    graph = model["graphs"][0]
    assert graph["id"] == "main"
    assert not (graph["nodes"] or graph["edges"] or graph["inputs"] or graph["outputs"])
    tensors = {t["name"]: t for t in graph["initializers"]}
    assert list(tensors) == ["encoder.weight", "encoder.bias", "head.weight", "head.ids"]
    bias = tensors["encoder.bias"]
    assert bias["dtype"] == "float16" and bias["source_dtype"] == "F16"
    assert bias["shape"] == [2, 3] and bias["byte_size"] == 12 and bias["group"] == "encoder"
    assert bias["provenance"] == "declared" and bias["external"] is False


def test_slices():
    result = ADAPTER.read_tensor_slice(GOOD, "encoder.weight", [1, 1], [2, 2])
    assert result["values"] == [2.5, 3.0, 4.5, 5.0]
    assert result["shape"] == [2, 2] and result["dtype"] == "float32" and result["exact"]
    assert ADAPTER.read_tensor_slice(GOOD, "encoder.weight", [], [])["shape"] == [3, 4]
    assert ADAPTER.read_tensor_slice(GOOD, "encoder.bias", [1, 0], [1, 3])["values"] == [
        0.0,
        4.0,
        -0.25,
    ]
    bf16 = ADAPTER.read_tensor_slice(GOOD, "head.weight", [], [])
    assert bf16["values"] == [1.0, -2.0, 0.5, "inf"] and bf16["exact"]
    assert bf16["dtype"] == "bfloat16" and "float32" in bf16["note"]
    ids = ADAPTER.read_tensor_slice(GOOD, "head.ids", [], [])
    assert ids["values"] == [1, -2, 2**62, 0]
    assert ADAPTER.read_tensor_slice(GOOD, "head.ids", [2, 0], [0, 2])["values"] == []


@pytest.mark.parametrize(
    ("starts", "lengths"),
    [([0], [1]), ([0, 0], [4, 1]), ([-1, 0], [1, 1]), ([0, 5], [1, 0]), ([0, 0], [1])],
)
def test_slice_errors(starts, lengths):
    coded(
        lambda: ADAPTER.read_tensor_slice(GOOD, "encoder.weight", starts, lengths),
        "INVALID_REQUEST",
    )


def test_missing_tensor_and_file(tmp_path):
    coded(lambda: ADAPTER.read_tensor_slice(GOOD, "nope", [], []), "INVALID_REQUEST", "not found")
    coded(lambda: ADAPTER.tensor_stats(GOOD, "nope"), "INVALID_REQUEST", "not found")
    coded(lambda: ADAPTER.inspect(str(tmp_path / "no.safetensors")), "ARTIFACT_NOT_FOUND")
    coded(lambda: ADAPTER.inspect("relative.safetensors"), "ARTIFACT_NOT_FOUND")


def test_slice_limit_and_block_reading(tmp_path):
    values = np.arange(5 * 7 * 300, dtype="<i4")
    path = write(
        tmp_path,
        "big.safetensors",
        make.safetensors_bytes([("t", "I32", [5, 7, 300], values.tobytes())]),
    )
    cube = values.reshape(5, 7, 300)
    for starts, lengths in (
        ([1, 2, 3], [2, 3, 4]),
        ([0, 0, 0], [2, 7, 290]),
        ([4, 6, 0], [1, 1, 300]),
    ):
        got = ADAPTER.read_tensor_slice(path, "t", starts, lengths)["values"]
        window = tuple(slice(s, s + n) for s, n in zip(starts, lengths, strict=True))
        assert got == cube[window].reshape(-1).tolist()
    assert len(ADAPTER.read_tensor_slice(path, "t", [], [])["values"]) <= 4096
    coded(
        lambda: ADAPTER.read_tensor_slice(path, "t", [0, 0, 0], [5, 7, 300]),
        "INVALID_REQUEST",
        "4096",
    )


def test_float8(tmp_path):
    path = write(
        tmp_path,
        "f8.safetensors",
        make.safetensors_bytes(
            [
                ("a", "F8_E4M3", [4], bytes([0x38, 0xC0, 0x01, 0x7F])),
                ("b", "F8_E5M2", [4], bytes([0x3C, 0xC0, 0x7C, 0x7E])),
            ]
        ),
    )
    assert ADAPTER.read_tensor_slice(path, "a", [], [])["values"] == [1.0, -2.0, 2.0**-9, "nan"]
    assert ADAPTER.read_tensor_slice(path, "b", [], [])["values"] == [1.0, -2.0, "inf", "nan"]


def test_stats_exact():
    stats = ADAPTER.tensor_stats(GOOD, "encoder.weight")
    assert stats["exact"] and stats["element_count"] == 12 and stats["sampled_elements"] == 12
    assert stats["min"] == 0.0 and stats["max"] == 5.5 and stats["mean"] == 2.75
    assert ADAPTER.tensor_stats(GOOD, "head.weight")["inf_count"] == 1


def test_stats_sampled_and_cancelled(tmp_path, monkeypatch):
    monkeypatch.setattr(format_support, "STATS_EXACT_LIMIT", 1000)
    monkeypatch.setattr(format_support, "SAMPLE_BLOCK_ELEMENTS", 10)
    monkeypatch.setattr(format_support, "SAMPLE_BLOCKS", 8)
    data = np.arange(5000, dtype="<f4")
    path = write(
        tmp_path, "s.safetensors", make.safetensors_bytes([("t", "F32", [5000], data.tobytes())])
    )
    stats = ADAPTER.tensor_stats(path, "t")
    assert not stats["exact"] and stats["sampled_elements"] == 80
    assert stats["element_count"] == 5000 and stats["min"] == 0 and stats["max"] == 4999
    cancelled = ADAPTER.tensor_stats(path, "t", is_active=lambda: False)
    assert cancelled["sampled_elements"] == 0 and not cancelled["exact"]


@pytest.mark.parametrize(
    ("name", "words"),
    [
        ("bad_header_too_large", "100 MiB"),
        ("bad_json", "JSON"),
        ("bad_overlap", "overlap"),
        ("bad_out_of_range", "outside"),
        ("bad_byte_size", "byte size"),
        ("truncated", "outside"),
    ],
)
def test_malformed_fixtures(name, words):
    path = str(FORMATS / "safetensors" / f"{name}.safetensors")
    coded(lambda: ADAPTER.inspect(path), "ARTIFACT_CORRUPT", words)
    coded(lambda: ADAPTER.convert(path), "ARTIFACT_CORRUPT")


@pytest.mark.parametrize(
    "header",
    [
        b'{"a":{"dtype":"F32","shape":[1],"data_offsets":[0,4]},"a":{}}',
        b'{"a":{"dtype":"F99","shape":[1],"data_offsets":[0,4]}}',
        b'{"a":{"dtype":"F32","shape":[-1],"data_offsets":[0,4]}}',
        b'{"a":{"dtype":"F32","shape":[true],"data_offsets":[0,4]}}',
        b'{"a":{"dtype":"F32","shape":[1],"data_offsets":[0]}}',
        b'{"a":{"dtype":"F32","shape":[1],"data_offsets":[2,6]}}',
        b'{"__metadata__":{"a":1},"a":{"dtype":"F32","shape":[1],"data_offsets":[0,4]}}',
        b'{"a":' + b"[" * 100_000,
    ],
)
def test_malformed_headers(tmp_path, header):
    path = write(tmp_path, "m.safetensors", make.safetensors_raw(header, bytes(4)))
    coded(lambda: ADAPTER.inspect(path), "ARTIFACT_CORRUPT")


def test_tensor_list_is_cut(tmp_path, monkeypatch):
    monkeypatch.setattr(format_support, "MAX_TENSORS", 2)
    ir, _ = ADAPTER.convert(GOOD)
    assert len(ir["model"]["graphs"][0]["initializers"]) == 2
    assert "2 tensors were left out" in ir["model"]["warnings"][0]


def test_reading_does_not_modify_the_file():
    before = hashlib.sha256(open(GOOD, "rb").read()).digest()
    ADAPTER.convert(GOOD)
    ADAPTER.tensor_stats(GOOD, "encoder.weight")
    assert hashlib.sha256(open(GOOD, "rb").read()).digest() == before


def test_fuzz(tmp_path):
    good = make.safetensors_files()["weights.safetensors"]
    assert fuzz(ADAPTER, good, tmp_path, ".safetensors") > 50
    # A huge declared length must be refused before anything is allocated.
    for length in (2**63, 2**64 - 1, 100 * 1024 * 1024):
        path = write(tmp_path, "h.safetensors", struct.pack("<Q", length) + b"{")
        coded(lambda p=path: ADAPTER.inspect(p), "ARTIFACT_CORRUPT")
    assert json.dumps(ADAPTER.inspect(GOOD))


def test_default_slice_of_an_empty_tensor_reads_nothing(tmp_path):
    data = make.safetensors_bytes(
        [("empty", "F32", [0, 5000], b""), ("next", "F32", [2], struct.pack("<2f", 1, 2))]
    )
    path = write(tmp_path, "e.safetensors", data)
    result = ADAPTER.read_tensor_slice(path, "empty", [], [])
    assert result["values"] == [] and result["shape"] == [0, 4096]
