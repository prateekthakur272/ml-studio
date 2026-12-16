"""The registry behind the RPCs, and ONNX equivalence."""

import json
import shutil

import grpc
import numpy as np
import pytest
from format_fixtures import FORMATS, REPO, coded
from mlstudio.runtime.v1 import runtime_pb2 as pb
from test_server import AUTH, stub  # noqa: F401  (fixture)

from adapters import onnx_adapter
from adapters.onnx_format import ADAPTER as ONNX
from worker.server import ERROR_HEADER

CASES = [
    ("safetensors", FORMATS / "safetensors" / "weights.safetensors", "encoder.weight"),
    ("gguf", FORMATS / "gguf" / "tiny.gguf", "blk.0.attn.weight"),
    ("numpy", FORMATS / "numpy" / "matrix.npy", "matrix"),
    ("numpy", FORMATS / "numpy" / "arrays.npz", "weights"),
    ("onnx", REPO / "fixtures" / "onnx" / "tiny_cnn.onnx", None),
]


def graph_of(stub, path):  # noqa: F811
    chunks = stub.GetGraph(pb.GetGraphRequest(path=path), metadata=AUTH, timeout=10)
    return json.loads(b"".join(c.data for c in chunks))


def assert_coded(call, status, code):
    with pytest.raises(grpc.RpcError) as error:
        call()
    assert error.value.code() == status
    assert dict(error.value.trailing_metadata())[ERROR_HEADER] == code


@pytest.mark.parametrize(("format_id", "file", "tensor"), CASES)
def test_every_rpc(stub, format_id, file, tensor):  # noqa: F811
    path = str(file)
    info = stub.InspectArtifact(pb.InspectArtifactRequest(path=path), metadata=AUTH, timeout=10)
    assert info.format == format_id and info.size_bytes == file.stat().st_size
    ir = graph_of(stub, path)
    assert ir["model"]["source_format"] == format_id
    name = tensor or ir["model"]["graphs"][0]["initializers"][0]["name"]
    reply = stub.ReadTensorSlice(
        pb.ReadTensorSliceRequest(path=path, tensor_name=name), metadata=AUTH, timeout=10
    )
    values = json.loads(reply.values_json)
    assert values and len(values) == int(np.prod(reply.shape)) and reply.dtype
    stats = json.loads(
        stub.GetTensorStats(
            pb.GetTensorStatsRequest(path=path, tensor_name=name), metadata=AUTH, timeout=10
        ).stats_json
    )
    assert set(stats) == {
        "min",
        "max",
        "mean",
        "std",
        "nan_count",
        "inf_count",
        "zero_count",
        "element_count",
        "exact",
        "sampled_elements",
    }
    assert stats["exact"] and stats["element_count"] >= len(values)


def test_rpc_errors(stub, tmp_path):  # noqa: F811
    path = str(CASES[0][1])
    invalid = grpc.StatusCode.INVALID_ARGUMENT

    def slice_of(**kwargs):
        return lambda: stub.ReadTensorSlice(
            pb.ReadTensorSliceRequest(**kwargs), metadata=AUTH, timeout=10
        )

    assert_coded(slice_of(path=path, tensor_name="nope"), invalid, "INVALID_REQUEST")
    assert_coded(
        slice_of(path=path, tensor_name="head.ids", starts=[0], lengths=[9]),
        invalid,
        "INVALID_REQUEST",
    )
    assert_coded(
        slice_of(path=str(tmp_path / "no.gguf"), tensor_name="a"),
        grpc.StatusCode.NOT_FOUND,
        "ARTIFACT_NOT_FOUND",
    )
    assert_coded(
        lambda: stub.DescribeModel(pb.DescribeModelRequest(path=path), metadata=AUTH, timeout=10),
        invalid,
        "UNSUPPORTED_FORMAT",
    )
    assert_coded(
        lambda: stub.RunInference(
            pb.RunInferenceRequest(path=path, mode="tensors"), metadata=AUTH, timeout=10
        ),
        invalid,
        "UNSUPPORTED_FORMAT",
    )
    assert_coded(
        lambda: list(
            stub.StreamCamera(pb.StreamCameraRequest(path=path), metadata=AUTH, timeout=10)
        ),
        invalid,
        "UNSUPPORTED_FORMAT",
    )
    corrupt = str(FORMATS / "safetensors" / "bad_json.safetensors")
    assert_coded(lambda: graph_of(stub, corrupt), invalid, "ARTIFACT_CORRUPT")


def test_consent_code_is_a_failed_precondition(stub, monkeypatch):  # noqa: F811
    from adapters.base.errors import AdapterError
    from adapters.safetensors_format import ADAPTER

    def refuse(_path):
        raise AdapterError("UNSAFE_FORMAT_REQUIRES_CONSENT", "Not loaded.")

    monkeypatch.setattr(ADAPTER, "inspect", refuse)
    request = pb.InspectArtifactRequest(path=str(CASES[0][1]))
    assert_coded(
        lambda: stub.InspectArtifact(request, metadata=AUTH, timeout=10),
        grpc.StatusCode.FAILED_PRECONDITION,
        "UNSAFE_FORMAT_REQUIRES_CONSENT",
    )


def test_mismatch_note_reaches_the_client(stub, tmp_path):  # noqa: F811
    path = str(shutil.copy(CASES[0][1], tmp_path / "model.gguf"))
    info = stub.InspectArtifact(pb.InspectArtifactRequest(path=path), metadata=AUTH, timeout=10)
    assert info.format == "safetensors" and "does not match" in info.warnings[-1]
    assert "does not match" in graph_of(stub, path)["model"]["warnings"][-1]


@pytest.mark.parametrize("name", ["tiny_cnn", "branching", "residual_block"])
def test_onnx_results_are_unchanged(stub, name):  # noqa: F811
    path = str(REPO / "fixtures" / "onnx" / f"{name}.onnx")
    info = stub.InspectArtifact(pb.InspectArtifactRequest(path=path), metadata=AUTH, timeout=10)
    assert info == pb.InspectArtifactResponse(**onnx_adapter.inspect(path))
    expected = json.dumps(onnx_adapter.convert(path)[0], separators=(",", ":"), allow_nan=False)
    chunks = stub.GetGraph(pb.GetGraphRequest(path=path), metadata=AUTH, timeout=10)
    assert b"".join(c.data for c in chunks) == expected.encode()


def _model(tmp_path, *initializers):
    from onnx import TensorProto, helper

    graph = helper.make_graph(
        [helper.make_node("Identity", ["x"], ["y"])],
        "g",
        [helper.make_tensor_value_info("x", TensorProto.FLOAT, [1])],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, [1])],
        list(initializers),
    )
    path = tmp_path / "m.onnx"
    path.write_bytes(helper.make_model(graph).SerializeToString())
    return str(path)


def test_onnx_tensor_access(tmp_path):
    from onnx import TensorProto, helper

    external = helper.make_tensor("ext", TensorProto.FLOAT, [2], bytes(8), raw=True)
    external.ClearField("raw_data")
    external.data_location = TensorProto.EXTERNAL
    entry = external.external_data.add()
    entry.key, entry.value = "location", "weights.bin"
    short = helper.make_tensor("short", TensorProto.FLOAT, [1], bytes(4), raw=True)
    short.dims[0] = 9
    path = _model(
        tmp_path,
        helper.make_tensor("w", TensorProto.FLOAT, [2, 3], [0, 1, 2, 3, 4, 5]),
        helper.make_tensor("b", TensorProto.BFLOAT16, [2], b"\x80\x3f\x00\xc0", raw=True),
        helper.make_tensor("s", TensorProto.STRING, [1], [b"x"]),
        short,
        external,
    )
    assert ONNX.read_tensor_slice(path, "w", [1, 1], [1, 2])["values"] == [4.0, 5.0]
    assert ONNX.tensor_stats(path, "w")["mean"] == 2.5
    result = ONNX.read_tensor_slice(path, "b", [], [])
    assert result["values"] == [1.0, -2.0] and result["dtype"] == "bfloat16"
    assert ONNX.tensor_stats(path, "b")["min"] == -2.0
    coded(lambda: ONNX.read_tensor_slice(path, "ext", [], []), "INVALID_REQUEST", "external")
    coded(lambda: ONNX.tensor_stats(path, "ext"), "INVALID_REQUEST", "external")
    coded(lambda: ONNX.read_tensor_slice(path, "s", [], []), "INVALID_REQUEST", "not supported")
    coded(lambda: ONNX.read_tensor_slice(path, "x", [], []), "INVALID_REQUEST", "tensor not found")
    coded(lambda: ONNX.read_tensor_slice(path, "w", [0, 0], [3, 1]), "INVALID_REQUEST")
    coded(lambda: ONNX.read_tensor_slice(path, "short", [], []), "ARTIFACT_CORRUPT")
