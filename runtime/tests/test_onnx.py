import hashlib
import json
from pathlib import Path

import grpc
import numpy as np
import pytest
from mlstudio.runtime.v1 import runtime_pb2 as pb
from onnx import TensorProto, helper, numpy_helper, save
from test_server import AUTH, stub  # noqa: F401  (fixture)

from adapters import onnx_adapter
from adapters.base.errors import AdapterError
from worker.server import ERROR_HEADER

FIXTURES = Path(__file__).resolve().parents[2] / "fixtures" / "onnx"
TINY = str(FIXTURES / "tiny_cnn.onnx")


def graphs(path):
    ir, _ = onnx_adapter.convert(str(path))
    return ir["model"], {g["id"]: g for g in ir["model"]["graphs"]}


def test_converts_graph_with_dynamic_and_inferred_shapes():
    model, by_id = graphs(TINY)
    main = by_id["main"]
    assert model["support_level"] == "full" and model["warnings"] == []
    assert [n["operator"] for n in main["nodes"]][:2] == ["Conv", "Relu"]
    assert main["nodes"][0]["source_id"] == "conv"
    assert main["inputs"][0]["shape"] == ["batch", 3, 8, 8]
    assert main["inputs"][0]["provenance"] == "declared"
    inferred = {v["name"]: v for v in main["values"]}
    assert inferred["c"]["shape"] == ["batch", 4, 8, 8]
    assert inferred["c"]["provenance"] == "inferred"
    weight = next(t for t in main["initializers"] if t["name"] == "w")
    assert (weight["shape"], weight["dtype"], weight["byte_size"]) == ([4, 3, 3, 3], "float32", 432)
    assert {"from": "main/n0", "to": "main/n1", "tensor": "c"} in main["edges"]


def test_preserves_subgraphs_and_unknown_operators():
    model, by_id = graphs(FIXTURES / "branching.onnx")
    choose, custom = by_id["main"]["nodes"]
    branches = [i for a in choose["attributes"] for i in a["graph_ids"]]
    assert len(branches) == 2 and all(by_id[i]["parent_node"] == choose["id"] for i in branches)
    assert custom["support_level"] == "unknown" and custom["domain"] == "com.example"
    assert custom["attributes"] == [{"name": "alpha", "type": "float", "value": 0.5}]
    assert model["support_level"] == "partial"
    assert "com.example:Mystery" in model["warnings"][0]


def test_non_finite_attributes_and_unnamed_nodes_survive_json(tmp_path):
    node = helper.make_node("Clip", ["x"], ["y"], weird=float("nan"), many=list(range(1500)))
    x = helper.make_tensor_value_info("x", TensorProto.FLOAT, None)
    graph = helper.make_graph([node], "g", [x], [x])
    save(helper.make_model(graph), tmp_path / "m.onnx")
    ir, _ = onnx_adapter.convert(str(tmp_path / "m.onnx"))
    json.dumps(ir, allow_nan=False)
    node = ir["model"]["graphs"][0]["nodes"][0]
    assert node["source_id"] is None
    attributes = {a["name"]: a for a in node["attributes"]}
    assert attributes["weird"]["value"] == "nan"
    assert attributes["many"]["total_items"] == 1500
    assert ir["model"]["graphs"][0]["inputs"][0]["shape"] is None


@pytest.mark.parametrize("location", ["weights.bin", "../../secret"])
def test_external_data_is_reported_not_opened(tmp_path, location):
    tensor = helper.make_tensor("w", TensorProto.FLOAT, [2], [0, 0])
    del tensor.float_data[:]
    tensor.data_location = TensorProto.EXTERNAL
    tensor.external_data.add(key="location", value=location)
    y = helper.make_tensor_value_info("y", TensorProto.FLOAT, [2])
    graph = helper.make_graph([helper.make_node("Identity", ["w"], ["y"])], "g", [], [y], [tensor])
    save(helper.make_model(graph), tmp_path / "m.onnx")
    result = onnx_adapter.inspect(str(tmp_path / "m.onnx"))
    text = " ".join(result["warnings"])
    assert "external files" in text
    assert ("outside the model folder" in text) == location.startswith("..")


def test_inspect_does_not_modify_the_file():
    before = hashlib.sha256(Path(TINY).read_bytes()).hexdigest()
    result = onnx_adapter.inspect(TINY)
    assert (result["artifact_kind"], result["node_count"]) == ("complete", 5)
    assert hashlib.sha256(Path(TINY).read_bytes()).hexdigest() == before


@pytest.mark.parametrize(
    ("content", "name", "code"),
    [
        (b"not a model", "m.onnx", "ARTIFACT_CORRUPT"),
        (b"", "m.onnx", "ARTIFACT_CORRUPT"),
        (Path(TINY).read_bytes()[:200], "m.onnx", "ARTIFACT_CORRUPT"),
        (b"x", "m.pt", "UNSUPPORTED_FORMAT"),
        (None, "missing.onnx", "ARTIFACT_NOT_FOUND"),
    ],
)
def test_bad_artifacts_fail_with_a_code(tmp_path, content, name, code):
    if content is not None:
        (tmp_path / name).write_bytes(content)
    with pytest.raises(AdapterError) as error:
        onnx_adapter.inspect(str(tmp_path / name))
    assert error.value.code == code


def test_graph_is_streamed_over_rpc(stub):  # noqa: F811
    chunks = stub.GetGraph(pb.GetGraphRequest(path=TINY), metadata=AUTH, timeout=30)
    ir = json.loads(b"".join(c.data for c in chunks))
    assert ir["schema_version"] == "1.1"


def test_rpc_errors_carry_the_code(stub):  # noqa: F811
    request = pb.InspectArtifactRequest(path=str(FIXTURES / "corrupt.onnx"))
    with pytest.raises(grpc.RpcError) as error:
        stub.InspectArtifact(request, metadata=AUTH, timeout=30)
    assert (ERROR_HEADER, "ARTIFACT_CORRUPT") in error.value.trailing_metadata()


RESIDUAL = FIXTURES / "residual_block.onnx"


def stats_of(tmp_path, tensor):
    y = helper.make_tensor_value_info("y", tensor.data_type, list(tensor.dims))
    graph = helper.make_graph(
        [helper.make_node("Identity", [tensor.name], ["y"])], "g", [], [y], [tensor]
    )
    save(helper.make_model(graph), tmp_path / "m.onnx")
    ir, _ = onnx_adapter.convert(str(tmp_path / "m.onnx"))
    return ir["model"]["graphs"][0]["initializers"][0]["stats"]


def test_initializer_statistics_are_exact_and_json_safe(tmp_path):
    values = np.array([[1.0, -2.0, 3.0], [4.0, np.nan, np.inf]], dtype=np.float32)
    stats = stats_of(tmp_path, numpy_helper.from_array(values, "w"))
    json.dumps(stats, allow_nan=False)
    assert stats["status"] == "exact" and stats["reason"] is None
    assert (stats["element_count"], stats["analyzed_count"]) == (6, 6)
    assert (stats["min"], stats["max"], stats["mean"]) == (-2.0, 4.0, 1.5)
    assert stats["nonfinite_count"] == 2
    assert stats["first_values"][:3] == [1.0, -2.0, 3.0]
    assert stats["first_values"][4] == "nan"


def test_large_tensors_are_labelled_partial(tmp_path, monkeypatch):
    monkeypatch.setattr(onnx_adapter, "STATS_EXACT_LIMIT", 100)
    monkeypatch.setattr(onnx_adapter, "STATS_PARTIAL_LIMIT", 40)
    tensor = numpy_helper.from_array(np.arange(1000, dtype=np.float32), "w")
    stats = stats_of(tmp_path, tensor)
    assert stats["status"] == "partial"
    assert (stats["element_count"], stats["analyzed_count"]) == (1000, 40)
    assert (stats["min"], stats["max"]) == (0.0, 39.0)
    assert "first 40 of 1,000" in stats["reason"]


def test_large_tensors_without_raw_data_are_unavailable(tmp_path, monkeypatch):
    monkeypatch.setattr(onnx_adapter, "STATS_EXACT_LIMIT", 10)
    tensor = helper.make_tensor("w", TensorProto.FLOAT, [50], [1.0] * 50)
    stats = stats_of(tmp_path, tensor)
    assert stats["status"] == "unavailable" and stats["element_count"] == 50
    assert "min" not in stats


def test_model_wide_budget_skips_later_tensors(tmp_path, monkeypatch):
    monkeypatch.setattr(onnx_adapter, "STATS_MODEL_BUDGET", 10)
    first = numpy_helper.from_array(np.ones(10, dtype=np.float32), "a")
    second = numpy_helper.from_array(np.ones(10, dtype=np.float32), "b")
    outputs = [helper.make_tensor_value_info("y", TensorProto.FLOAT, [10])]
    graph = helper.make_graph(
        [helper.make_node("Add", ["a", "b"], ["y"])], "g", [], outputs, [first, second]
    )
    save(helper.make_model(graph), tmp_path / "m.onnx")
    ir, _ = onnx_adapter.convert(str(tmp_path / "m.onnx"))
    a, b = ir["model"]["graphs"][0]["initializers"]
    assert a["stats"]["status"] == "exact"
    assert b["stats"]["status"] == "unavailable" and "large model" in b["stats"]["reason"]


def test_external_and_string_tensors_have_no_values(tmp_path):
    external = helper.make_tensor("w", TensorProto.FLOAT, [2], [0, 0])
    del external.float_data[:]
    external.data_location = TensorProto.EXTERNAL
    external.external_data.add(key="location", value="weights.bin")
    assert stats_of(tmp_path, external)["status"] == "unavailable"
    strings = helper.make_tensor("s", TensorProto.STRING, [1], [b"a"])
    assert stats_of(tmp_path, strings)["status"] == "unavailable"


def test_operator_documentation_is_recorded_once_per_operator():
    model, by_id = graphs(RESIDUAL)
    conv = model["operators"]["ai.onnx:Conv"]
    assert conv["since_version"] == 11 and "convolution" in conv["doc"].lower()
    assert [p["name"] for p in conv["inputs"]] == ["X", "W", "B"]
    assert conv["inputs"][2]["option"] == "optional"
    assert conv["attributes"]["kernel_shape"]["description"]
    operators = {n["operator"] for n in by_id["main"]["nodes"]}
    assert {k.split(":")[1] for k in model["operators"]} == operators


def test_unknown_operators_have_no_documentation():
    model, _ = graphs(FIXTURES / "branching.onnx")
    assert "com.example:Mystery" not in model["operators"]


def test_model_properties_are_carried():
    model, by_id = graphs(RESIDUAL)
    assert model["doc_string"].startswith("Synthetic classifier")
    assert model["metadata_props"] == {"author": "ML Studio fixtures", "license": "CC0-1.0"}
    assert (model["model_version"], model["ir_version"]) == (3, 8)
    assert by_id["main"]["doc_string"].startswith("A small residual")
    weight = next(t for t in by_id["main"]["initializers"] if t["name"] == "stem.weight")
    assert weight["stats"]["status"] == "exact" and weight["stats"]["element_count"] == 216
    constant_free = [n for n in by_id["main"]["nodes"] if n["doc_string"]]
    assert constant_free == []


def test_tensor_attributes_carry_statistics(tmp_path):
    value = numpy_helper.from_array(np.array([1, 2, 3], dtype=np.int64), "c")
    node = helper.make_node("Constant", [], ["y"], value=value)
    y = helper.make_tensor_value_info("y", TensorProto.INT64, [3])
    save(helper.make_model(helper.make_graph([node], "g", [], [y])), tmp_path / "m.onnx")
    ir, _ = onnx_adapter.convert(str(tmp_path / "m.onnx"))
    attribute = ir["model"]["graphs"][0]["nodes"][0]["attributes"][0]
    assert attribute["value"]["stats"]["max"] == 3.0


def test_ir_matches_the_published_schema():
    jsonschema = pytest.importorskip("jsonschema")
    schema = json.loads((FIXTURES.parents[1] / "schemas/model-ir/model-ir.schema.json").read_text())
    for name in ("tiny_cnn", "branching", "residual_block"):
        ir, _ = onnx_adapter.convert(str(FIXTURES / f"{name}.onnx"))
        jsonschema.validate(json.loads(json.dumps(ir, allow_nan=False)), schema)
