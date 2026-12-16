import json
import shutil

import pytest
from onnx import TensorProto, helper
from pg_support import DYNAMIC, MULTI, NCHW, NHWC, TEXT, identity_model, write_model

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import signature
from adapters.onnx_runtime.sessions import SessionCache


def describe(path):
    return signature.describe(str(path), cache=SessionCache())


def test_nchw_classifier():
    sig = describe(NCHW)
    assert sig["schema_version"] == "1.0"
    assert sig["model"]["name"] == "classifier" and sig["model"]["size_bytes"] > 0
    assert sig["inputs"] == [
        {
            "name": "input",
            "dtype": "float32",
            "shape": ["batch", 3, 32, 32],
            "role_hint": "image",
        }
    ]
    assert sig["outputs"] == [{"name": "logits", "dtype": "float32", "shape": ["batch", 5]}]
    assert sig["suggested_mode"] == "image"
    assert sig["image"] == {
        "input": "input",
        "layout": "NCHW",
        "channels": 3,
        "height": 32,
        "width": 32,
        "dtype": "float32",
    }
    assert sig["text"] is None
    assert sig["labels"]["count"] == 5 and sig["labels"]["path"].endswith("labels.txt")
    assert "CPUExecutionProvider" in sig["providers"]
    assert sig["capabilities"] == {"image": True, "text": False, "camera": True, "tensors": True}
    assert sig["warnings"] == []
    json.dumps(sig, allow_nan=False)


def test_nhwc_uint8():
    sig = describe(NHWC)
    assert sig["image"]["layout"] == "NHWC" and sig["image"]["dtype"] == "uint8"
    assert (sig["image"]["height"], sig["image"]["width"], sig["image"]["channels"]) == (16, 16, 3)
    assert sig["inputs"][0]["role_hint"] == "image" and sig["suggested_mode"] == "image"
    assert sig["labels"] is None


def test_dynamic_image_has_null_sizes():
    sig = describe(DYNAMIC)
    assert sig["inputs"][0]["shape"] == ["batch", 3, "height", "width"]
    assert sig["image"]["height"] is None and sig["image"]["width"] is None


def test_text_model_finds_tokenizer_and_labels():
    sig = describe(TEXT)
    assert sig["suggested_mode"] == "text" and sig["image"] is None
    assert [i["role_hint"] for i in sig["inputs"]] == ["text_ids", "attention_mask"]
    text = sig["text"]
    assert text["input_ids"] == "input_ids" and text["attention_mask"] == "attention_mask"
    assert text["token_type_ids"] is None and text["max_length"] is None
    assert text["tokenizer_path"].endswith("tokenizer.json")
    assert text["labels"] == ["NEG", "POS"]
    assert sig["capabilities"]["text"] and not sig["capabilities"]["image"]


def test_generic_model_suggests_tensors():
    sig = describe(MULTI)
    assert sig["suggested_mode"] == "tensors"
    assert sig["image"] is None and sig["text"] is None
    assert [i["role_hint"] for i in sig["inputs"]] == ["other", "other"]
    assert sig["inputs"][1] == {
        "name": "idx",
        "dtype": "int64",
        "shape": ["batch"],
        "role_hint": "other",
    }
    assert sig["capabilities"]["tensors"] is True


def test_text_without_sidecar_files(tmp_path):
    shutil.copy(TEXT, tmp_path / "m.onnx")
    sig = describe(tmp_path / "m.onnx")
    assert sig["text"]["tokenizer_path"] is None and sig["text"]["labels"] is None


def test_labels_file_variants(tmp_path):
    model = identity_model(tmp_path)
    assert describe(model)["labels"] is None
    (tmp_path / "classes.txt").write_text("a\nb\n\n")
    assert describe(model)["labels"]["count"] == 2
    (tmp_path / "labels.txt").write_text("x\ny\nz\n")
    assert describe(model)["labels"]["count"] == 3  # labels.txt wins over classes.txt


def test_id2label_is_ordered_and_tolerates_junk(tmp_path):
    shutil.copy(TEXT, tmp_path / "m.onnx")
    config = tmp_path / "config.json"
    config.write_text(json.dumps({"id2label": {"2": "C", "0": "A", "1": "B"}}))
    assert describe(tmp_path / "m.onnx")["text"]["labels"] == ["A", "B", "C"]
    for junk in ("not json", json.dumps({"id2label": {"x": "y"}}), json.dumps({"id2label": []})):
        config.write_text(junk)
        assert describe(tmp_path / "m.onnx")["text"]["labels"] is None


def test_static_sequence_length_is_reported(tmp_path):
    graph = helper.make_graph(
        [helper.make_node("Identity", ["input_ids"], ["y"])],
        "g",
        [helper.make_tensor_value_info("input_ids", TensorProto.INT32, ["batch", 16])],
        [helper.make_tensor_value_info("y", TensorProto.INT32, ["batch", 16])],
    )
    sig = describe(write_model(tmp_path / "m.onnx", graph))
    assert sig["text"]["max_length"] == 16 and sig["inputs"][0]["dtype"] == "int32"


def test_unknown_rank_is_null_and_warned(tmp_path):
    graph = helper.make_graph(
        [helper.make_node("Identity", ["x"], ["y"])],
        "g",
        [helper.make_tensor_value_info("x", TensorProto.FLOAT, None)],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)],
    )
    sig = describe(write_model(tmp_path / "m.onnx", graph))
    assert sig["inputs"][0]["shape"] is None
    assert any("unknown rank" in w for w in sig["warnings"])
    assert sig["suggested_mode"] == "tensors"


@pytest.mark.parametrize(
    ("shape", "layout"),
    [(["b", 1, 28, 28], "NCHW"), (["b", 28, 28, 1], "NHWC"), (["b", 224, 224, 3], "NHWC")],
)
def test_layout_detection(tmp_path, shape, layout):
    sig = describe(identity_model(tmp_path, shape=shape))
    assert sig["image"]["layout"] == layout


def test_non_image_shapes_are_not_images(tmp_path):
    for shape in (["b", 4], ["b", 5, 32, 32], ["b", 3, 8]):
        assert describe(identity_model(tmp_path, shape=shape))["image"] is None


@pytest.mark.parametrize(
    ("path", "code"),
    [("relative.onnx", "ARTIFACT_NOT_FOUND"), ("/nonexistent/m.onnx", "ARTIFACT_NOT_FOUND")],
)
def test_bad_paths(path, code):
    with pytest.raises(AdapterError) as error:
        signature.describe(path, cache=SessionCache())
    assert error.value.code == code


def test_wrong_extension_and_garbage(tmp_path):
    (tmp_path / "m.txt").write_text("x")
    (tmp_path / "bad.onnx").write_bytes(b"\x00not an onnx model")
    for name, code in (("m.txt", "UNSUPPORTED_FORMAT"), ("bad.onnx", "ARTIFACT_CORRUPT")):
        with pytest.raises(AdapterError) as error:
            signature.describe(str(tmp_path / name), cache=SessionCache())
        assert error.value.code == code
