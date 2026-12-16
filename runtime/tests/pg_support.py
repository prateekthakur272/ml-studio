"""Helpers shared by the playground tests."""

import hashlib
import io
import json
import shutil
from pathlib import Path

import numpy as np
from mlstudio.runtime.v1 import runtime_pb2 as pb
from onnx import TensorProto, helper, save
from PIL import Image
from test_server import AUTH

PLAYGROUND = Path(__file__).resolve().parents[2] / "fixtures" / "playground"
NCHW = PLAYGROUND / "image_nchw" / "classifier.onnx"
NHWC = PLAYGROUND / "image_nhwc_uint8" / "colors.onnx"
DYNAMIC = PLAYGROUND / "image_dynamic" / "dynamic.onnx"
TEXT = PLAYGROUND / "text_classifier" / "sentiment.onnx"
MULTI = PLAYGROUND / "tensors_multi" / "gather_mul.onnx"
UNSAFE = PLAYGROUND / "unsafe_external" / "escape.onnx"

TYPES = {
    "float32": TensorProto.FLOAT,
    "float16": TensorProto.FLOAT16,
    "int64": TensorProto.INT64,
    "int32": TensorProto.INT32,
    "uint8": TensorProto.UINT8,
    "bool": TensorProto.BOOL,
    "string": TensorProto.STRING,
}


def copy_fixtures(destination: Path) -> Path:
    shutil.copytree(PLAYGROUND, destination)
    return destination


def snapshot(folder: Path) -> dict[str, str]:
    """Hash of every file under `folder`, to prove nothing was written or changed."""
    return {
        str(p.relative_to(folder)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in sorted(folder.rglob("*"))
        if p.is_file()
    }


def image_bytes(size=(64, 48), color=(200, 30, 60), fmt="PNG", mode="RGB") -> bytes:
    buffer = io.BytesIO()
    Image.new(mode, size, color).save(buffer, fmt)
    return buffer.getvalue()


def noise_png(size=(64, 48), seed=0) -> bytes:
    data = np.random.default_rng(seed).integers(0, 256, (size[1], size[0], 3), dtype=np.uint8)
    buffer = io.BytesIO()
    Image.fromarray(data).save(buffer, "PNG")
    return buffer.getvalue()


def identity_model(folder: Path, dtype="float32", shape=("batch", 4), name="identity.onnx") -> Path:
    """x -> Identity -> y, for checking exactly what was fed."""
    kind = TYPES[dtype]
    graph = helper.make_graph(
        [helper.make_node("Identity", ["x"], ["y"])],
        "identity",
        [helper.make_tensor_value_info("x", kind, list(shape))],
        [helper.make_tensor_value_info("y", kind, list(shape))],
    )
    return write_model(folder / name, graph)


def write_model(path: Path, graph) -> Path:
    model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
    model.ir_version = 8
    path.parent.mkdir(parents=True, exist_ok=True)
    save(model, path)
    return path


def run_rpc(stub, path, mode, options=None, image=b"", provider=""):
    request = pb.RunInferenceRequest(
        path=str(path),
        mode=mode,
        options_json=json.dumps(options or {}).encode(),
        image=image,
        provider=provider,
    )
    return json.loads(stub.RunInference(request, metadata=AUTH, timeout=60).result_json)


def describe_rpc(stub, path):
    response = stub.DescribeModel(
        pb.DescribeModelRequest(path=str(path)), metadata=AUTH, timeout=60
    )
    return json.loads(response.signature_json)
