"""The TFLite adapter: detection, IR, constant values, statistics, damaged files."""

import json
import math
import random
import shutil

import numpy as np
import pytest
from mlstudio.runtime.v1 import runtime_pb2 as pb
from pytorch_support import hashes
from test_server import AUTH, stub  # noqa: F401  (fixture)
from tflite_support import CUSTOM, FIXTURES, FLOAT, INT8, MULTI, TEXT, UINT8, Builder

from adapters import registry
from adapters.base.errors import AdapterError
from adapters.tflite_format import ADAPTER, flat

ALL = (FLOAT, INT8, UINT8, MULTI, TEXT, CUSTOM)


def fails(code, call):
    with pytest.raises(AdapterError) as error:
        call()
    assert error.value.code == code, str(error.value)
    return str(error.value)


def model_of(path):
    return ADAPTER.convert(path)[0]["model"]


def test_identity_and_sniff(tmp_path):
    assert (ADAPTER.id, ADAPTER.extensions, ADAPTER.supports_inference) == (
        "tflite",
        (".tflite",),
        True,
    )
    assert ADAPTER.available() == (True, None)
    assert all(ADAPTER.sniff(path) for path in ALL)
    other = tmp_path / "a.tflite"
    other.write_bytes(b"not a model")
    assert not ADAPTER.sniff(str(other)) and not ADAPTER.sniff(str(tmp_path / "absent"))


def test_inspect():
    result = ADAPTER.inspect(FLOAT)
    assert result == {
        "format": "tflite",
        "artifact_kind": "complete",
        "model_name": "model",
        "framework": "TensorFlow Lite",
        "framework_version": "",
        "support_level": "full",
        "warnings": [],
        "size_bytes": result["size_bytes"],
        "node_count": 3,
    }


def test_ir_shape():
    model = model_of(FLOAT)
    graph = model["graphs"][0]
    assert model["source_format"] == "tflite" and model["support_level"] == "full"
    assert [n["operator"] for n in graph["nodes"]] == ["MEAN", "FULLY_CONNECTED", "SOFTMAX"]
    node = graph["nodes"][1]
    assert node["domain"] == "tflite" and node["id"] == "main/n1"
    assert node["inputs"] == ["pooled", "dense/kernel", "dense/bias"]
    assert node["outputs"] == ["logits"]
    attributes = {a["name"]: a["value"] for a in node["attributes"]}
    assert attributes["fused_activation_function"] == "NONE"
    assert {a["name"] for a in graph["nodes"][2]["attributes"]} == {"beta"}
    assert [t["name"] for t in graph["initializers"]] == ["axes", "dense/kernel", "dense/bias"]
    assert [t["name"] for t in graph["inputs"]] == ["serving_default_image:0"]
    assert [t["name"] for t in graph["outputs"]] == ["StatefulPartitionedCall:0"]
    assert [t["name"] for t in graph["values"]] == ["pooled", "logits"]
    assert {"from": "main/n0", "to": "main/n1", "tensor": "pooled"} in graph["edges"]
    kernel = graph["initializers"][1]
    assert (kernel["shape"], kernel["dtype"], kernel["byte_size"]) == ([4, 3], "float32", 48)
    assert kernel["source_dtype"] == "FLOAT32"
    details = model["format_details"]
    assert details["min_runtime_version"] == "2.5.0" and details["subgraph_count"] == 1
    assert details["description"] == "tiny float colour classifier"
    assert details["signatures"][0]["inputs"] == [
        {"name": "image", "tensor": "serving_default_image:0"}
    ]
    assert details["metadata"] == [{"name": "min_runtime_version", "size": 6}]
    json.dumps(model, allow_nan=False)


def test_quantisation_records_and_dynamic_shapes():
    graph = model_of(INT8)["graphs"][0]
    kernel = next(t for t in graph["initializers"] if t["name"] == "dense/kernel")
    assert kernel["quantization"]["scheme"] == "per_tensor"
    assert kernel["quantization"]["zero_point"] == 0 and kernel["dtype"] == "int8"
    assert graph["inputs"][0]["quantization"]["zero_point"] == -128
    multi = model_of(MULTI)["graphs"][0]
    assert multi["inputs"][0]["shape"] == [None, 4] and multi["inputs"][0]["byte_size"] is None
    per_axis = next(t for t in multi["initializers"] if t["name"] == "per_axis")
    assert per_axis["quantization"] == {
        "scheme": "per_axis",
        "scale": [0.5, 0.25],
        "zero_point": [0, 1],
        "axis": 0,
    }


def test_constant_values_and_statistics():
    got = ADAPTER.read_tensor_slice(FLOAT, "dense/kernel", [1, 0], [2, 3])
    assert got == {
        "dtype": "float32",
        "shape": [2, 3],
        "values": [-4.0, 8.0, -4.0, -4.0, -4.0, 8.0],
        "exact": True,
        "note": "",
    }
    assert ADAPTER.read_tensor_slice(FLOAT, "axes", [], [])["values"] == [1, 2]
    stats = ADAPTER.tensor_stats(FLOAT, "dense/kernel")
    assert (stats["min"], stats["max"], stats["mean"], stats["exact"]) == (-4.0, 8.0, 0.25, True)


def test_quantised_values_are_dequantised():
    got = ADAPTER.read_tensor_slice(INT8, "dense/kernel", [0, 0], [1, 3])
    assert got["dtype"] == "float32" and got["exact"] is False
    assert "int8" in got["note"] and "zero point 0" in got["note"]
    np.testing.assert_allclose(got["values"], [8, -4, -4], atol=8 / 127)
    assert math.isclose(ADAPTER.tensor_stats(INT8, "dense/kernel")["max"], 8, rel_tol=1e-6)
    axis = ADAPTER.read_tensor_slice(MULTI, "per_axis", [], [])
    assert axis["values"] == [0.5, 1.0, 1.5, 0.75, 1.0, 1.25]
    second_row = ADAPTER.read_tensor_slice(MULTI, "per_axis", [1, 1], [1, 2])
    assert second_row["values"] == [1.0, 1.25]


@pytest.mark.parametrize("name", ["pooled", "logits", "serving_default_image:0"])
def test_activations_have_no_values(name):
    message = fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(FLOAT, name, [], []))
    assert message == "this tensor has no stored values"
    fails("INVALID_REQUEST", lambda: ADAPTER.tensor_stats(FLOAT, name))


@pytest.mark.parametrize(
    "starts,lengths", [([0], [1]), ([0, 0], [5, 1]), ([-1, 0], [1, 1]), ([0, 3], [1, 1])]
)
def test_bad_slices_and_names(starts, lengths):
    fails(
        "INVALID_REQUEST",
        lambda: ADAPTER.read_tensor_slice(FLOAT, "dense/kernel", starts, lengths),
    )
    fails("INVALID_REQUEST", lambda: ADAPTER.read_tensor_slice(FLOAT, "nope", [], []))


def built(tmp_path, build, name="m.tflite") -> str:
    builder = Builder("test")
    inputs, outputs = build(builder)
    builder.save(tmp_path / name, inputs, outputs)
    return str(tmp_path / name)


def test_unsupported_values_and_repeated_names(tmp_path):
    def build(b):
        x = b.tensor("same", [1])
        y = b.tensor("same", [1], data=[2.0])
        z = b.tensor("", [1])
        b.op("ADD", [x, y], [z])
        return [x], [z]

    path = built(tmp_path, build)
    graph = model_of(path)["graphs"][0]
    assert graph["nodes"][0]["inputs"] == ["same", "same~0.1"]
    assert graph["outputs"][0]["name"] == "tensor_2"
    assert ADAPTER.read_tensor_slice(path, "same~0.1", [], [])["values"] == [2.0]


def test_custom_operators_are_listed_as_such():
    model = model_of(CUSTOM)
    node = model["graphs"][0]["nodes"][0]
    assert node["operator"] == "custom:MLStudioNoSuchOp" and node["support_level"] == "unknown"
    assert model["support_level"] == "partial" and "custom operators" in model["warnings"][0]


def test_subgraphs_have_their_parent_node(tmp_path):
    from ai_edge_litert import schema_py_generated as schema

    builder = Builder("branches")
    condition = builder.tensor("condition", [1])
    out = builder.tensor("out", [1])
    builder.op("ADD", [condition, condition], [out])
    operator = builder.graph.operators[0]
    builder.model.operatorCodes[0].builtinCode = schema.BuiltinOperator.IF
    builder.model.operatorCodes[0].deprecatedBuiltinCode = schema.BuiltinOperator.IF
    options = schema.IfOptionsT()
    options.thenSubgraphIndex, options.elseSubgraphIndex = 1, 1
    operator.builtinOptionsType = schema.BuiltinOptions.IfOptions
    operator.builtinOptions = options
    branch = schema.SubGraphT()
    branch.name, branch.tensors, branch.operators = "then", [], []
    branch.inputs, branch.outputs = [], []
    builder.model.subgraphs.append(branch)
    builder.save(tmp_path / "if.tflite", [condition], [out])
    graphs = model_of(str(tmp_path / "if.tflite"))["graphs"]
    assert [g["id"] for g in graphs] == ["main", "main/sub1"]
    assert graphs[1]["parent_node"] == "main/n0"
    assert graphs[0]["nodes"][0]["attributes"][0]["graph_ids"] == ["main/sub1"]


@pytest.mark.parametrize(
    "data",
    [b"", b"TFL3", b"\0\0\0\0TFL3", b"\xff\xff\xff\x7fTFL3" + b"\0" * 32, b"\x10\0\0\0NOPE" * 4],
)
def test_truncated_and_foreign_files(tmp_path, data):
    path = tmp_path / "bad.tflite"
    path.write_bytes(data)
    fails("ARTIFACT_CORRUPT", lambda: ADAPTER.inspect(str(path)))


def test_missing_file(tmp_path):
    fails("ARTIFACT_NOT_FOUND", lambda: ADAPTER.inspect(str(tmp_path / "no.tflite")))
    fails("ARTIFACT_NOT_FOUND", lambda: ADAPTER.describe_model(str(tmp_path / "no.tflite")))


def test_mutated_files_only_raise_coded_errors(tmp_path):
    random.seed(11)
    sources = [open(path, "rb").read() for path in ALL]
    for number in range(1200):
        data = bytearray(random.choice(sources))
        for _ in range(random.randint(1, 4)):
            position = random.randrange(8, len(data))
            data[position : position + 4] = random.choice(
                [b"\xff\xff\xff\x7f", b"\xff\xff\xff\xff", b"\0\0\0\0", random.randbytes(4)]
            )
        if number % 5 == 0:
            data = data[: random.randrange(8, len(data))]
        path = tmp_path / f"{number}.tflite"
        path.write_bytes(bytes(data))
        try:
            json.dumps(ADAPTER.convert(str(path)), allow_nan=False)
            ADAPTER.tensor_stats(str(path), "dense/kernel")
        except AdapterError:
            pass


def test_claimed_counts_are_bounded(monkeypatch):
    for limit in ("MAX_SUBGRAPHS", "MAX_OPERATORS", "MAX_TENSORS", "MAX_TOTAL_IO"):
        monkeypatch.setattr(flat, limit, 0)
        with pytest.raises(AdapterError) as error:
            flat.read_model(FLOAT)
        assert error.value.code == "ARTIFACT_CORRUPT"
        monkeypatch.undo()


def test_no_file_is_modified():
    before = hashes(FIXTURES)
    for path in ALL:
        ADAPTER.convert(path)
        for record in model_of(path)["graphs"][0]["initializers"]:
            ADAPTER.read_tensor_slice(path, record["name"], [], [])
            ADAPTER.tensor_stats(path, record["name"])
    assert hashes(FIXTURES) == before


def test_registry_and_rpc(stub, tmp_path):  # noqa: F811
    assert registry.detect(FLOAT).id == "tflite"
    renamed = shutil.copy(FLOAT, tmp_path / "model.bin")
    assert registry.detect(str(renamed)).id == "tflite"

    def call(method, request):
        return method(request, metadata=AUTH, timeout=20)

    assert call(stub.InspectArtifact, pb.InspectArtifactRequest(path=INT8)).node_count == 3
    chunks = call(stub.GetGraph, pb.GetGraphRequest(path=INT8))
    assert json.loads(b"".join(c.data for c in chunks))["model"]["source_format"] == "tflite"
    sliced = call(
        stub.ReadTensorSlice, pb.ReadTensorSliceRequest(path=INT8, tensor_name="dense/bias")
    )
    assert sliced.dtype == "float32" and not sliced.exact and sliced.note
    stats = call(
        stub.GetTensorStats, pb.GetTensorStatsRequest(path=FLOAT, tensor_name="dense/kernel")
    )
    assert json.loads(stats.stats_json)["mean"] == 0.25
