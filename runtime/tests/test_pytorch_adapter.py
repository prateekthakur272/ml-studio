"""The PyTorch adapter on real checkpoints: IR, values, statistics, limits, RPC."""

import json
import math
import shutil
import struct
import zipfile

import grpc
import numpy as np
import pytest
from pytorch_support import (
    FIXTURES,
    checkpoint,
    hashes,
    proto,
    recompressed,
    state_dict,
    tensor,
    text,
    zipped,
)
from rpc import pb
from test_server import AUTH, stub  # noqa: F401  (fixture)

from adapters import format_support as fs
from adapters import registry
from adapters.base import tensors as base_tensors
from adapters.base.errors import AdapterError
from adapters.pytorch_format import ADAPTER, archive, catalog, values
from services.common import ERROR_HEADER

STATE = str(FIXTURES / "state_dict.pt")
CHECKPOINT = str(FIXTURES / "checkpoint.pt")
VIEWS = str(FIXTURES / "views.bin")
SCRIPT = str(FIXTURES / "torchscript.pt")

BASE = np.arange(24, dtype=np.float32).reshape(4, 6)
EXPECTED = {
    "base": BASE,
    "tail": BASE[2:],
    "transposed": BASE.T,
    "every_other": BASE[:, ::2],
    "column": BASE[:, 1],
    "expanded": np.tile(np.array([7, 8], np.float32), (3, 1)),
    "param": np.arange(4, dtype=np.float32).reshape(2, 2) / 4,
    "empty": np.zeros((0, 3), np.float32),
    "scalar": np.array(3, np.int64),
    "fp16": np.array([0.5, -1.0], np.float16),
    "fp64": np.array([3.141592653589793]),
    "i64": np.array([2**62 + 1, -5], np.int64),
    "i32": np.array([-7, 7], np.int32),
    "i16": np.array([-300, 300], np.int16),
    "i8": np.array([-128, 127], np.int8),
    "u8": np.array([0, 255], np.uint8),
    "bools": np.array([True, False, True]),
}


def graph_of(path):
    ir, size = ADAPTER.convert(path)
    return ir, ir["model"]["graphs"][0], size


def fails(code, call):
    with pytest.raises(AdapterError) as error:
        call()
    assert error.value.code == code, str(error.value)
    return str(error.value)


def check_slice(path, name, expected, starts, lengths):
    got = ADAPTER.read_tensor_slice(path, name, starts, lengths)
    window = tuple(slice(s, s + n) for s, n in zip(starts, lengths, strict=True))
    want = expected[window] if starts else expected
    if want.size or starts:
        assert got["shape"] == list(want.shape)
    else:  # a default slice of an empty tensor: only its emptiness matters
        assert 0 in got["shape"]
    assert got["values"] == want.reshape(-1).tolist()
    assert got["exact"] is True


def test_adapter_identity():
    assert (ADAPTER.id, ADAPTER.supports_inference) == ("pytorch", False)
    assert ADAPTER.extensions == (".pt", ".pth", ".bin")
    assert ADAPTER.available() == (True, None)


def test_sniff(tmp_path):
    for name in ("state_dict.pt", "views.bin", "torchscript.pt", "legacy.pt", "full_model.pt"):
        assert ADAPTER.sniff(str(FIXTURES / name)), name
    assert not ADAPTER.sniff(str(FIXTURES / "not_torch.pt"))
    assert not ADAPTER.sniff(str(tmp_path / "absent.pt"))
    other = tmp_path / "a.npz"
    other.write_bytes(zipped({"x.npy": b"\x93NUMPY"}))
    assert not ADAPTER.sniff(str(other))


def test_state_dict_ir():
    ir, graph, size = graph_of(STATE)
    assert ir["schema_version"] == "1.1" and size == (FIXTURES / "state_dict.pt").stat().st_size
    model = ir["model"]
    assert model["source_format"] == "pytorch"
    assert model["support_level"] == "full" and model["warnings"] == []
    assert model["format_details"] == {
        "layout": "state_dict",
        "top_level_keys": [t["name"] for t in graph["initializers"]],
        "non_tensor_entries": {},
        "archive_name": "state_dict",
        "byte_order": "little",
    }
    assert graph["id"] == "main" and graph["parent_node"] is None
    for key in ("nodes", "edges", "inputs", "outputs", "values"):
        assert graph[key] == []
    first = graph["initializers"][0]
    assert first == {
        "name": "fc1.weight",
        "shape": [3, 4],
        "dtype": "float32",
        "source_dtype": "torch.float32",
        "provenance": "declared",
        "byte_size": 48,
        "external": False,
        "group": "fc1",
    }
    json.dumps(ir, allow_nan=False)


def test_state_dict_inspect():
    assert ADAPTER.inspect(STATE) == {
        "format": "pytorch",
        "artifact_kind": "weights_only",
        "model_name": "state_dict",
        "framework": "PyTorch",
        "framework_version": "",
        "support_level": "full",
        "warnings": [],
        "size_bytes": (FIXTURES / "state_dict.pt").stat().st_size,
        "node_count": 0,
    }


def test_nested_checkpoint():
    ir, graph, _ = graph_of(CHECKPOINT)
    details = ir["model"]["format_details"]
    assert details["layout"] == "checkpoint"
    assert details["top_level_keys"] == [
        "epoch",
        "loss",
        "run_name",
        "model_state_dict",
        "optimizer_state_dict",
    ]
    entries = details["non_tensor_entries"]
    assert (entries["epoch"], entries["loss"], entries["run_name"]) == (7, 0.25, "tiny")
    assert entries["model_state_dict"] == {"type": "dict", "items": 8, "tensors": 8}
    assert entries["optimizer_state_dict"]["tensors"] == 15
    names = [t["name"] for t in graph["initializers"]]
    assert "model_state_dict.fc1.weight" in names
    assert "optimizer_state_dict.state.0.exp_avg" in names
    nested = graph_of(str(FIXTURES / "nested.pth"))[0]["model"]["format_details"]
    assert nested["layout"] == "nested_state_dict"


def test_views_have_logical_shapes_and_values():
    ir, graph, _ = graph_of(VIEWS)
    records = {t["name"]: t for t in graph["initializers"]}
    assert list(records) == ir["model"]["format_details"]["top_level_keys"]
    assert ir["model"]["format_details"]["shared_storages"] == 1
    for name, expected in EXPECTED.items():
        assert records[name]["shape"] == list(expected.shape), name
        assert records[name]["byte_size"] == expected.nbytes, name
        check_slice(VIEWS, name, expected, [], [])


@pytest.mark.parametrize("name", ["base", "tail", "transposed", "every_other", "expanded"])
def test_random_slices_of_strided_views(name):
    expected = EXPECTED[name]
    generator = np.random.default_rng(3)
    for _ in range(25):
        starts = [int(generator.integers(0, d + 1)) for d in expected.shape]
        lengths = [
            int(generator.integers(0, d - s + 1))
            for d, s in zip(expected.shape, starts, strict=True)
        ]
        check_slice(VIEWS, name, expected, starts, lengths)


def test_far_apart_reads_and_deflated_members(tmp_path, monkeypatch):
    monkeypatch.setattr(values, "NEAR_SPAN_BYTES", 4)
    monkeypatch.setattr(values, "RUN_GAP_BYTES", 8)
    monkeypatch.setattr(values, "RUN_BYTES", 16)
    deflated = recompressed(FIXTURES / "views.bin", tmp_path / "deflated.pt")
    for path in (VIEWS, deflated):
        for name, expected in EXPECTED.items():
            check_slice(path, name, expected, [], [])
        check_slice(path, "transposed", EXPECTED["transposed"], [1, 1], [4, 3])
    assert ADAPTER.tensor_stats(deflated, "base")["mean"] == 11.5


def test_deflated_streams_go_backwards_and_stop_at_a_budget(tmp_path, monkeypatch):
    data = np.arange(4096, dtype=np.float32)
    path = checkpoint(
        tmp_path / "a.pt",
        state_dict(w=tensor((4096,), (1,), numel=4096)),
        {"0": data},
        compression=zipfile.ZIP_DEFLATED,
    )
    with archive.Archive(path) as opened:
        storage = opened.open_storage("0")
        assert storage.read(8000, 4) == data.tobytes()[8000:8004]
        assert storage.read(0, 4) == data.tobytes()[:4]
    monkeypatch.setattr(archive, "MAX_SKIP_BYTES", 100)
    fails("RESOURCE_EXHAUSTED", lambda: ADAPTER.read_tensor_slice(path, "w", [4000], [1]))


def test_large_tensors_are_not_read_whole(tmp_path, monkeypatch):
    data = np.arange(3_000_000, dtype=np.float32)
    path = checkpoint(
        tmp_path / "big.pt",
        state_dict(w=tensor((3000, 1000), (1000, 1), numel=data.size)),
        {"0": data},
    )
    read = []
    original = archive.Storage.read

    def counting(self, offset, count):
        read.append(count)
        return original(self, offset, count)

    monkeypatch.setattr(archive.Storage, "read", counting)
    got = ADAPTER.read_tensor_slice(path, "w", [2999, 990], [1, 10])
    assert got["values"] == data[-10:].tolist() and sum(read) == 40
    read.clear()
    default = ADAPTER.read_tensor_slice(path, "w", [], [])
    assert default["shape"] == [4, 1000] and sum(read) == 16_000


def test_non_finite_bf16_and_bool():
    got = ADAPTER.read_tensor_slice(VIEWS, "bf16", [], [])
    assert got["values"] == [1.5, -2.25, "inf", "nan"]
    assert got["dtype"] == "bfloat16" and "float32" in got["note"]
    stats = ADAPTER.tensor_stats(VIEWS, "bf16")
    assert (stats["nan_count"], stats["inf_count"], stats["max"]) == (1, 1, 1.5)
    assert ADAPTER.read_tensor_slice(VIEWS, "bools", [1], [2])["values"] == [False, True]


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_statistics_match_numpy(name):
    expected = EXPECTED[name]
    stats = ADAPTER.tensor_stats(VIEWS, name)
    assert stats["element_count"] == expected.size == stats["sampled_elements"]
    assert stats["exact"] is True
    if not expected.size:
        assert stats["mean"] is None
        return
    wide = expected.astype(np.float64)
    assert stats["min"] == wide.min() and stats["max"] == wide.max()
    assert math.isclose(stats["mean"], wide.mean(), rel_tol=1e-12)
    assert math.isclose(stats["std"], wide.std(), rel_tol=1e-9, abs_tol=1e-9) or name == "i64"


def test_sampled_statistics_and_cancellation(monkeypatch):
    for module in (fs, base_tensors):
        monkeypatch.setattr(module, "STATS_EXACT_LIMIT", 8)
    monkeypatch.setattr(fs, "SAMPLE_BLOCK_ELEMENTS", 2)
    monkeypatch.setattr(fs, "SAMPLE_BLOCKS", 3)
    for name in ("base", "every_other"):
        stats = ADAPTER.tensor_stats(VIEWS, name)
        assert stats["exact"] is False and stats["sampled_elements"] == 6
    monkeypatch.undo()
    stats = ADAPTER.tensor_stats(VIEWS, "base", is_active=lambda: False)
    assert stats["exact"] is False and stats["sampled_elements"] == 0


@pytest.mark.parametrize(
    "starts,lengths",
    [([0], [1]), ([0, 0], [5, 1]), ([-1, 0], [1, 1]), ([0, 0], [-1, 1]), ([4, 0], [1, 1])],
)
def test_bad_slices(starts, lengths):
    fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(VIEWS, "base", starts, lengths))


def test_too_large_a_slice_and_unknown_names(tmp_path):
    path = checkpoint(
        tmp_path / "a.pt",
        state_dict(w=tensor((5000,), (1,), numel=5000)),
        {"0": bytes(20000)},
    )
    fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(path, "w", [0], [4097]))
    fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(path, "nope", [], []))
    fails("INVALID_REQUEST", lambda: ADAPTER.tensor_stats(path, "nope"))


def test_complex_values_are_not_supported(tmp_path):
    path = checkpoint(
        tmp_path / "a.pt",
        state_dict(w=tensor((2,), (1,), storage="ComplexFloatStorage", numel=2)),
        {"0": bytes(16)},
    )
    assert graph_of(path)[1]["initializers"][0]["dtype"] == "complex64"
    fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(path, "w", [], []))
    fails("INVALID_REQUEST", lambda: ADAPTER.tensor_stats(path, "w"))


def test_big_endian_archives(tmp_path):
    path = checkpoint(
        tmp_path / "a.pt",
        state_dict(w=tensor((2,), (1,), numel=2)),
        {"0": np.array([1.5, -2], ">f4")},
        {"byteorder": b"big"},
    )
    assert ADAPTER.read_tensor_slice(path, "w", [], [])["values"] == [1.5, -2.0]
    assert graph_of(path)[0]["model"]["format_details"]["byte_order"] == "big"


def test_storage_that_is_missing_or_too_small(tmp_path):
    path = checkpoint(
        tmp_path / "a.pt",
        state_dict(
            short=tensor((4,), (1,), key="0"),
            outside=tensor((4,), (1,), offset=2, key="1"),
            gone=tensor((4,), (1,), key="9"),
        ),
        {"0": bytes(8), "1": bytes(16)},
    )
    model = graph_of(path)[0]["model"]
    assert model["support_level"] == "partial"
    assert model["warnings"] == [
        "The data of 1 tensor is missing from the archive.",
        "2 tensors extend past the stored data.",
    ]
    for name in ("short", "outside", "gone"):
        fails("ARTIFACT_CORRUPT", lambda n=name: ADAPTER.read_tensor_slice(path, n, [], []))
        fails("ARTIFACT_CORRUPT", lambda n=name: ADAPTER.tensor_stats(path, n))


def test_tensor_list_is_cut_at_the_limit(monkeypatch, tmp_path):
    copy = shutil.copy(VIEWS, tmp_path / "cut.pt")
    monkeypatch.setattr(catalog, "MAX_TENSORS", 3)
    model = graph_of(str(copy))[0]["model"]
    assert len(model["graphs"][0]["initializers"]) == 3
    assert "15 were left out" in model["warnings"][0]


def test_non_tensor_entries_are_bounded(tmp_path):
    entries = b"".join(text(f"k{i}") + text("v" * 1000) for i in range(150))
    path = checkpoint(tmp_path / "a.pt", proto(b"}(" + entries + b"u"))
    details = graph_of(path)[0]["model"]["format_details"]
    assert len(details["top_level_keys"]) == 100 == len(details["non_tensor_entries"])
    assert len(details["non_tensor_entries"]["k0"]) == 203


def test_torchscript():
    ir, graph, _ = graph_of(SCRIPT)
    model = ir["model"]
    assert model["format_details"]["layout"] == "torchscript"
    assert model["support_level"] == "partial" and "cannot be run" in model["warnings"][0]
    records = {t["name"]: t for t in graph["initializers"]}
    assert records["fc1.weight"]["shape"] == [3, 4]
    assert ADAPTER.inspect(SCRIPT)["artifact_kind"] == "complete"
    want = ADAPTER.read_tensor_slice(STATE, "fc1.weight", [], [])["values"]
    assert ADAPTER.read_tensor_slice(SCRIPT, "fc1.weight", [], [])["values"] == want


@pytest.mark.parametrize(
    "fixture,code,words",
    [
        ("legacy.pt", "UNSUPPORTED_FORMAT", "legacy"),
        ("truncated.pt", "ARTIFACT_CORRUPT", "truncated"),
        ("bomb_claim.pt", "RESOURCE_EXHAUSTED", "too large"),
        ("not_torch.pt", "UNSUPPORTED_FORMAT", "data.pkl"),
    ],
)
def test_refused_files(fixture, code, words):
    assert words in fails(code, lambda: ADAPTER.inspect(str(FIXTURES / fixture)))


def test_archive_limits(tmp_path, monkeypatch):
    def write(name, data):
        path = tmp_path / name
        path.write_bytes(data)
        return str(path)

    pickle = state_dict()
    # A pickle that inflates more than 1000:1.
    bomb = zipped({"m/data.pkl": pickle + bytes(10_000_000)}, zipfile.ZIP_DEFLATED)
    assert "implausibly" in fails(
        "ARTIFACT_CORRUPT", lambda: ADAPTER.inspect(write("bomb.pt", bomb))
    )
    two = zipped({"a/data.pkl": pickle, "b/data.pkl": pickle})
    fails("ARTIFACT_CORRUPT", lambda: ADAPTER.inspect(write("two.pt", two)))
    bad_order = zipped({"data.pkl": pickle, "byteorder": b"middle"})
    fails("ARTIFACT_CORRUPT", lambda: ADAPTER.inspect(write("order.pt", bad_order)))
    bare = write("bare.pt", zipped({"data.pkl": pickle}))
    assert ADAPTER.inspect(bare)["support_level"] == "full"
    fails("UNSUPPORTED_FORMAT", lambda: ADAPTER.inspect(write("junk.pt", b"junkjunk")))
    fails("ARTIFACT_NOT_FOUND", lambda: ADAPTER.inspect(str(tmp_path / "absent.pt")))
    fails("ARTIFACT_NOT_FOUND", lambda: ADAPTER.inspect("relative.pt"))
    monkeypatch.setattr(archive, "MAX_ENTRIES", 2)
    many = zipped({"data.pkl": pickle, "a": b"", "b": b""})
    fails("RESOURCE_EXHAUSTED", lambda: ADAPTER.inspect(write("many.pt", many)))
    monkeypatch.setattr(archive, "MAX_MEMBER_BYTES", 2)
    fresh = write("fresh.pt", zipped({"data.pkl": pickle}))
    fails("RESOURCE_EXHAUSTED", lambda: ADAPTER.inspect(fresh))


def test_damaged_archives_only_raise_coded_errors(tmp_path):
    data = (FIXTURES / "state_dict.pt").read_bytes()
    generator = np.random.default_rng(5)
    for number in range(300):
        damaged = bytearray(data)
        for position in generator.integers(0, len(data), int(generator.integers(1, 6))):
            damaged[position] ^= int(generator.integers(1, 256))
        if number % 3 == 0:
            damaged = damaged[: int(generator.integers(0, len(data)))]
        path = tmp_path / f"{number}.pt"
        path.write_bytes(bytes(damaged))
        for call in (
            lambda p=str(path): ADAPTER.inspect(p),
            lambda p=str(path): ADAPTER.tensor_stats(p, "fc1.weight"),
        ):
            try:
                call()
            except AdapterError:
                pass


def test_central_directory_claims_are_checked(tmp_path):
    data = bytearray(zipped({"data.pkl": state_dict()}))
    end = data.rindex(b"PK\x05\x06")
    struct.pack_into("<I", data, end + 12, 2**31)  # directory size
    path = tmp_path / "a.pt"
    path.write_bytes(bytes(data))
    fails("RESOURCE_EXHAUSTED", lambda: ADAPTER.inspect(str(path)))


def test_no_file_is_modified():
    before = hashes(FIXTURES)
    for path in FIXTURES.iterdir():
        try:
            ADAPTER.inspect(str(path))
            for record in ADAPTER.convert(str(path))[0]["model"]["graphs"][0]["initializers"]:
                ADAPTER.read_tensor_slice(str(path), record["name"], [], [])
                ADAPTER.tensor_stats(str(path), record["name"])
        except AdapterError:
            pass
    assert hashes(FIXTURES) == before


def test_through_the_registry(tmp_path):
    assert registry.detect(STATE).id == "pytorch"
    assert registry.detect(SCRIPT).id == "pytorch"
    renamed = shutil.copy(STATE, tmp_path / "weights.ckpt")
    found = registry.resolve(str(renamed))
    assert found.adapter.id == "pytorch" and found.note is None, ".ckpt is a known extension"
    odd = shutil.copy(STATE, tmp_path / "weights.model")
    found = registry.resolve(str(odd))
    assert found.adapter.id == "pytorch" and "extension" in found.note
    fails("UNSUPPORTED_FORMAT", lambda: registry.runner_for(STATE))


def test_over_rpc(stub):  # noqa: F811
    def call(method, request):
        return method(request, metadata=AUTH, timeout=20)

    inspected = call(stub.InspectArtifact, pb.InspectArtifactRequest(path=VIEWS))
    assert inspected.format == "pytorch" and inspected.artifact_kind == "weights_only"
    chunks = call(stub.GetGraph, pb.GetGraphRequest(path=CHECKPOINT))
    model = json.loads(b"".join(c.data for c in chunks))["model"]
    assert model["format_details"]["layout"] == "checkpoint"
    sliced = call(
        stub.ReadTensorSlice,
        pb.ReadTensorSliceRequest(path=VIEWS, tensor_name="i64", starts=[0], lengths=[2]),
    )
    assert sliced.values_json == f"[{2**62 + 1},-5]" and sliced.exact
    stats = call(stub.GetTensorStats, pb.GetTensorStatsRequest(path=VIEWS, tensor_name="base"))
    assert json.loads(stats.stats_json)["mean"] == 11.5
    for request, code in (
        (str(FIXTURES / "malicious_system.pt"), "UNSAFE_FORMAT_REQUIRES_CONSENT"),
        (str(FIXTURES / "legacy.pt"), "UNSUPPORTED_FORMAT"),
    ):
        with pytest.raises(grpc.RpcError) as error:
            call(stub.InspectArtifact, pb.InspectArtifactRequest(path=request))
        assert (ERROR_HEADER, code) in error.value.trailing_metadata()
    with pytest.raises(grpc.RpcError) as error:
        call(stub.DescribeModel, pb.DescribeModelRequest(path=STATE))
    assert (ERROR_HEADER, "UNSUPPORTED_FORMAT") in error.value.trailing_metadata()


def test_a_full_model_is_read_without_importing_its_classes():
    path = str(FIXTURES / "full_model.pt")  # a real torch.save of an nn.Module defined in __main__
    summary = ADAPTER.inspect(path)
    assert summary["support_level"] == "partial" and summary["artifact_kind"] == "weights_only"
    assert (
        "not loaded or run" in summary["warnings"][0]
        and "__main__.TinyNet" in summary["warnings"][0]
    )
    ir, _ = ADAPTER.convert(path)
    model = ir["model"]
    assert model["format_details"]["layout"] == "pickled_model"
    assert "torch.nn.modules.linear.Linear" in model["format_details"]["classes"]
    found = {t["name"]: t["shape"] for t in model["graphs"][0]["initializers"]}
    # Layer names are the module's, not the pickle's `_modules` and `_parameters` plumbing.
    assert found["fc1.weight"] == [3, 4] and found["norm.running_mean"] == [3]
    assert not any("_modules" in name or "_parameters" in name for name in found)
    # Values and statistics come from the file's own storage, as for any checkpoint.
    stats = ADAPTER.tensor_stats(path, "fc1.bias")
    assert stats["element_count"] == 3
    assert len(ADAPTER.read_tensor_slice(path, "fc1.weight", [], [])["values"]) == 12
    assert "risky_references" not in model["format_details"]
