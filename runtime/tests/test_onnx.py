import hashlib
import json
from pathlib import Path

import grpc
import pytest
from mlstudio.runtime.v1 import runtime_pb2 as pb
from onnx import TensorProto, helper, save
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
    assert ir["schema_version"] == "1.0"


def test_rpc_errors_carry_the_code(stub):  # noqa: F811
    request = pb.InspectArtifactRequest(path=str(FIXTURES / "corrupt.onnx"))
    with pytest.raises(grpc.RpcError) as error:
        stub.InspectArtifact(request, metadata=AUTH, timeout=30)
    assert (ERROR_HEADER, "ARTIFACT_CORRUPT") in error.value.trailing_metadata()
