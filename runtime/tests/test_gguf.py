import math
import struct

import numpy as np
import pytest
from format_fixtures import FORMATS, coded, fuzz, make, write

from adapters.gguf_format import ADAPTER
from adapters.gguf_format.dequant import DEQUANTISERS
from adapters.gguf_format.types import TYPES

TINY = str(FORMATS / "gguf" / "tiny.gguf")


def test_committed_fixtures_match_the_generator():
    for name, data in make.gguf_files().items():
        assert (FORMATS / "gguf" / name).read_bytes() == data


def test_inspect_and_ir():
    assert ADAPTER.sniff(TINY)
    info = ADAPTER.inspect(TINY)
    assert info["format"] == "gguf" and info["model_name"] == "tiny-fixture"
    assert info["artifact_kind"] == "weights_only" and info["node_count"] == 0
    ir, size = ADAPTER.convert(TINY)
    assert size == info["size_bytes"]
    details = ir["model"]["format_details"]
    assert details["version"] == 3 and details["alignment"] == 32
    assert details["architecture"] == "llama"
    assert details["quantization_summary"] == {"float32": 1, "float16": 1, "q8_0": 1, "q4_0": 1}
    metadata = details["metadata"]
    assert metadata["test.uint8"] == 200 and metadata["test.int8"] == -100
    assert metadata["test.int16"] == -30000 and metadata["test.uint64"] == 2**63
    assert metadata["test.int64"] == -(2**62) and metadata["test.float64"] == 0.1
    assert metadata["test.bool"] is True and metadata["test.nan"] == "nan"
    assert len(metadata["test.long_string"]) == 500
    assert metadata["tokenizer.ggml.tokens"] == {"type": "string", "length": 3}
    assert metadata["test.scores"] == {"type": "float32", "length": 2}
    assert metadata["test.nested"] == {"type": "array", "length": 2}
    tensors = ir["model"]["graphs"][0]["initializers"]
    assert [(t["name"], t["shape"], t["dtype"], t["byte_size"]) for t in tensors] == [
        ("token_embd.weight", [2, 3], "float32", 24),
        ("blk.0.norm.weight", [4], "float16", 8),
        ("blk.0.attn.weight", [64], "q8_0", 68),
        ("blk.0.ffn.weight", [2, 32], "q4_0", 36),
    ]
    assert tensors[2]["source_dtype"] == "Q8_0"


def test_values():
    embd = ADAPTER.read_tensor_slice(TINY, "token_embd.weight", [1, 0], [1, 3])
    assert embd["values"] == [3.0, 4.0, 5.0] and embd["exact"]
    norm = ADAPTER.read_tensor_slice(TINY, "blk.0.norm.weight", [], [])
    assert norm["values"] == [1.0, -1.0, 0.5, 2.0]
    q8 = ADAPTER.read_tensor_slice(TINY, "blk.0.attn.weight", [30], [4])
    assert q8["values"] == [7.0, 7.5, 0.0, 2.0]
    assert q8["dtype"] == "float32" and not q8["exact"] and "q8_0" in q8["note"]
    q4 = ADAPTER.read_tensor_slice(TINY, "blk.0.ffn.weight", [0, 14], [2, 4])
    assert q4["values"] == [6.0, 7.0, -8.0, -7.0, 0.0, 0.0, 1.75, 1.75]
    stats = ADAPTER.tensor_stats(TINY, "blk.0.attn.weight")
    assert stats["exact"] and stats["element_count"] == 64
    assert stats["min"] == -8.0 and stats["max"] == 62.0
    assert ADAPTER.tensor_stats(TINY, "token_embd.weight")["max"] == 5.0


def test_unsupported_and_unknown_types(tmp_path):
    data = make.gguf_bytes([], [("a", [256], 10, bytes(84)), ("b", [8], 200, bytes(8))])
    path = write(tmp_path, "u.gguf", data)
    info = ADAPTER.inspect(path)
    assert info["support_level"] == "partial" and "does not know" in info["warnings"][0]
    for name, words in (("a", "values for q2_k are not supported"), ("b", "ggml_type_200")):
        coded(lambda n=name: ADAPTER.read_tensor_slice(path, n, [], []), "INVALID_REQUEST", words)
        coded(lambda n=name: ADAPTER.tensor_stats(path, n), "INVALID_REQUEST", words)


@pytest.mark.parametrize(
    ("name", "code", "words"),
    [
        ("bad_offset", "ARTIFACT_CORRUPT", "outside"),
        ("bad_metadata_count", "ARTIFACT_CORRUPT", "100,000"),
        ("bad_big_endian", "UNSUPPORTED_FORMAT", "Big-endian"),
        ("bad_magic", "ARTIFACT_CORRUPT", "not a GGUF"),
    ],
)
def test_malformed(name, code, words):
    path = str(FORMATS / "gguf" / f"{name}.gguf")
    coded(lambda: ADAPTER.inspect(path), code, words)


@pytest.mark.parametrize(
    "data",
    [
        make.gguf_bytes([("general.alignment", make.U32, 3)], []),
        make.gguf_bytes([], [("a", [33], make.T_Q8_0, bytes(68))]),
        make.gguf_bytes([], [("a", [1 << 50], make.T_F32, bytes(4))]),
        make.gguf_bytes([], [("a", [1], make.T_F32, bytes(4))] * 2),
        b"GGUF" + struct.pack("<IQQ", 3, 1 << 62, 0),
        b"GGUF" + struct.pack("<IQQ", 3, 0, 1) + struct.pack("<Q", 1 << 62) + bytes(16),
        # An array claiming more elements than the file can hold.
        b"GGUF"
        + struct.pack("<IQQ", 3, 0, 1)
        + make.gguf_string("k")
        + struct.pack("<IIQ", make.ARRAY, make.STRING, 1 << 60),
    ],
)
def test_hostile_values(tmp_path, data):
    path = write(tmp_path, "h.gguf", data)
    coded(lambda: ADAPTER.inspect(path), "ARTIFACT_CORRUPT")


def test_version_2_and_alignment(tmp_path):
    data = make.gguf_bytes(
        [("general.alignment", make.U32, 64)],
        [("a", [1], make.T_F32, struct.pack("<f", 7)), ("b", [1], make.T_F32, bytes(4))],
        version=2,
        alignment=64,
    )
    path = write(tmp_path, "v2.gguf", data)
    assert ADAPTER.read_tensor_slice(path, "a", [], [])["values"] == [7.0]
    assert ADAPTER.convert(path)[0]["model"]["format_details"]["version"] == 2


def test_quantised_slices_match_whole_tensor(tmp_path):
    rng = np.random.default_rng(5)
    raw = rng.integers(0, 256, 6 * 34, dtype=np.uint8)
    raw.reshape(6, 34)[:, :2] = np.frombuffer(struct.pack("<e", 0.5), dtype=np.uint8)
    path = write(
        tmp_path, "q.gguf", make.gguf_bytes([], [("t", [64, 3], make.T_Q8_0, raw.tobytes())])
    )
    whole = np.array(ADAPTER.read_tensor_slice(path, "t", [], [])["values"]).reshape(3, 64)
    part = ADAPTER.read_tensor_slice(path, "t", [1, 30], [2, 20])["values"]
    assert part == whole[1:3, 30:50].reshape(-1).tolist()


# -- dequantisers against loop transcriptions of ggml's reference code -------


def _f16(block, at):
    return struct.unpack_from("<e", block, at)[0]


def _ref_q8_0(b):
    return [_f16(b, 0) * struct.unpack_from("<b", b, 2 + i)[0] for i in range(32)]


def _ref_q4_0(b):
    d = _f16(b, 0)
    y = [0.0] * 32
    for j in range(16):
        y[j] = ((b[2 + j] & 15) - 8) * d
        y[j + 16] = ((b[2 + j] >> 4) - 8) * d
    return y


def _ref_q4_1(b):
    d, m = _f16(b, 0), _f16(b, 2)
    y = [0.0] * 32
    for j in range(16):
        y[j] = (b[4 + j] & 15) * d + m
        y[j + 16] = (b[4 + j] >> 4) * d + m
    return y


def _ref_q5(b, one):
    d = _f16(b, 0)
    m = _f16(b, 2) if one else 0.0
    at = 4 if one else 2
    qh = struct.unpack_from("<I", b, at)[0]
    y = [0.0] * 32
    for j in range(16):
        x0 = (b[at + 4 + j] & 15) | (((qh >> j) << 4) & 0x10)
        x1 = (b[at + 4 + j] >> 4) | ((qh >> (j + 12)) & 0x10)
        if not one:
            x0, x1 = x0 - 16, x1 - 16
        y[j] = x0 * d + m
        y[j + 16] = x1 * d + m
    return y


def _scale_min(j, q):
    if j < 4:
        return q[j] & 63, q[j + 4] & 63
    return (
        (q[j + 4] & 0xF) | ((q[j - 4] >> 6) << 4),
        (q[j + 4] >> 4) | ((q[j] >> 6) << 4),
    )


def _ref_k(b, five):
    d, low = _f16(b, 0), _f16(b, 2)
    scales = b[4:16]
    qh = b[16:48] if five else None
    q = 48 if five else 16
    y = [0.0] * 256
    u1, u2 = 1, 2
    for group in range(4):
        sc1, m1 = _scale_min(2 * group, scales)
        sc2, m2 = _scale_min(2 * group + 1, scales)
        for i in range(32):
            a, c = b[q + i] & 0xF, b[q + i] >> 4
            if five:
                a += 16 if qh[i] & u1 else 0
                c += 16 if qh[i] & u2 else 0
            y[group * 64 + i] = d * sc1 * a - low * m1
            y[group * 64 + 32 + i] = d * sc2 * c - low * m2
        q += 32
        u1, u2 = u1 << 2, u2 << 2
    return y


def _ref_q6_k(b):
    d = _f16(b, 208)
    scales = struct.unpack_from("<16b", b, 192)
    y = []
    ql, qh, sc = 0, 128, 0
    for _ in range(2):
        out = [0.0] * 128
        for i in range(32):
            s = i // 16
            q1 = ((b[ql + i] & 0xF) | (((b[qh + i] >> 0) & 3) << 4)) - 32
            q2 = ((b[ql + i + 32] & 0xF) | (((b[qh + i] >> 2) & 3) << 4)) - 32
            q3 = ((b[ql + i] >> 4) | (((b[qh + i] >> 4) & 3) << 4)) - 32
            q4 = ((b[ql + i + 32] >> 4) | (((b[qh + i] >> 6) & 3) << 4)) - 32
            out[i] = d * scales[sc + s] * q1
            out[i + 32] = d * scales[sc + s + 2] * q2
            out[i + 64] = d * scales[sc + s + 4] * q3
            out[i + 96] = d * scales[sc + s + 6] * q4
        y += out
        ql, qh, sc = ql + 64, qh + 32, sc + 8
    return y


REFERENCES = {
    "q8_0": (8, _ref_q8_0, (0,)),
    "q4_0": (2, _ref_q4_0, (0,)),
    "q4_1": (3, _ref_q4_1, (0, 2)),
    "q5_0": (6, lambda b: _ref_q5(b, False), (0,)),
    "q5_1": (7, lambda b: _ref_q5(b, True), (0, 2)),
    "q4_k": (12, lambda b: _ref_k(b, False), (0, 2)),
    "q5_k": (13, lambda b: _ref_k(b, True), (0, 2)),
    "q6_k": (14, _ref_q6_k, (208,)),
}


@pytest.mark.parametrize("name", list(REFERENCES))
def test_dequantiser_matches_reference(name):
    type_id, reference, half_offsets = REFERENCES[name]
    size = TYPES[type_id].size
    rng = np.random.default_rng(type_id)
    blocks = rng.integers(0, 256, (20, size), dtype=np.uint8)
    for row in blocks:
        for at in half_offsets:
            row[at : at + 2] = np.frombuffer(struct.pack("<e", rng.uniform(-2, 2)), dtype=np.uint8)
    got = DEQUANTISERS[name](blocks)
    assert got.shape == (20, TYPES[type_id].block)
    for row, values in zip(blocks, got, strict=True):
        expected = reference(bytes(row))
        assert all(
            math.isclose(a, b, rel_tol=1e-5, abs_tol=1e-4)
            for a, b in zip(values.tolist(), expected, strict=True)
        ), name


def test_hand_built_k_block():
    # d = 1, dmin = 1, all sub-block scales 2 and minima 1, every nibble 3.
    block = (
        struct.pack("<ee", 1.0, 1.0) + bytes([2] * 4 + [1] * 4 + [0x12] * 4) + bytes([0x33] * 128)
    )
    values = DEQUANTISERS["q4_k"](np.frombuffer(block, dtype=np.uint8).reshape(1, 144))[0]
    assert values[:32].tolist() == [2 * 3 - 1] * 32


def test_fuzz(tmp_path):
    good = make.gguf_files()["tiny.gguf"]
    assert fuzz(ADAPTER, good, tmp_path, ".gguf", rounds=500) > 50
