"""Box decoding for the layouts detectors use, on fixed outputs."""

import io

import numpy as np
import onnx
from onnx import TensorProto, helper
from PIL import Image

from adapters.onnx_runtime import detection, runner
from adapters.onnx_runtime.sessions import SessionCache


def detector(path, task="detect"):
    # Two classes, three candidates in a 64x64 input: two overlap, one is weak.
    rows = np.array(
        [[32, 32, 32, 16, 0.9, 0.0], [33, 32, 32, 16, 0.8, 0.0], [10, 10, 4, 4, 0.0, 0.1]],
        np.float32,
    ).T[None]
    graph = helper.make_graph(
        [helper.make_node("Constant", [], ["out"], value=onnx.numpy_helper.from_array(rows))],
        "g",
        [helper.make_tensor_value_info("images", TensorProto.FLOAT, [1, 3, 64, 64])],
        [helper.make_tensor_value_info("out", TensorProto.FLOAT, [1, 6, 3])],
    )
    model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
    model.ir_version = 9
    props = {"task": task, "stride": "32", "names": "{0: 'cat', 1: 'dog'}"}
    helper.set_model_props(model, props)
    onnx.save(model, path)
    return str(path)


def run(path):
    png = io.BytesIO()
    Image.new("RGB", (200, 100)).save(png, "PNG")
    return runner.run(path, "image", "{}", png.getvalue(), cache=SessionCache())


def test_boxes_are_suppressed_and_mapped_back_to_the_image(tmp_path):
    [prediction] = run(detector(tmp_path / "d.onnx"))["predictions"]
    assert prediction["kind"] == "detection"
    assert prediction["image_size"] == [200, 100]
    [box] = prediction["boxes"]
    assert (box["label"], box["score"]) == ("cat", 0.9)
    # 200x100 letterboxed into 64x64: scale 0.32, 16 rows of padding above.
    np.testing.assert_allclose(box["box"], [0.25, 0.25, 0.75, 0.75], atol=1e-4)


def test_a_model_that_is_not_a_detector_is_left_alone(tmp_path):
    result = run(detector(tmp_path / "s.onnx", task="segment"))
    assert all(p["kind"] != "detection" for p in result["predictions"])


def read(results, task="auto", resize="stretch", labels=None, **block):
    how = detection.settings({"task": task, "detection": block})
    found = detection.decode(
        results, how, detection.Declared(), labels, (200, 100), (100, 100), resize
    )
    return None if found is None else found["boxes"]


def test_separate_outputs_are_recognised_by_name():
    boxes = np.array([[[10, 20, 30, 40], [50, 50, 60, 60]]], np.float32)
    results = [("boxes", boxes), ("scores", np.array([[0.9, 0.1]], np.float32)),
               ("labels", np.array([[3, 1]]))]  # fmt: skip
    [box] = read(results)
    assert (box["label"], box["box"]) == ("class 3", [0.1, 0.2, 0.3, 0.4])


def test_normalised_centre_boxes_with_a_score_per_class():
    results = [("pred_boxes", np.array([[[0.5, 0.5, 0.2, 0.4]]], np.float32)),
               ("logits", np.array([[[-5.0, 5.0]]], np.float32))]  # fmt: skip
    [box] = read(results, labels=["no", "yes"])
    assert box["label"] == "yes" and box["score"] > 0.99
    np.testing.assert_allclose(box["box"], [0.4, 0.3, 0.6, 0.7], atol=1e-4)


def test_one_output_is_boxes_only_when_the_user_says_so():
    # centre, size, objectness, one class
    rows = np.zeros((1, 8, 6), np.float32)
    rows[0, 0] = [50, 50, 20, 20, 0.8, 0.5]
    assert read([("out", rows)]) is None
    [box] = read([("out", rows)], task="detection", layout="objectness")
    assert box["score"] == 0.4
    np.testing.assert_allclose(box["box"], [0.4, 0.4, 0.6, 0.6], atol=1e-4)


def test_a_bad_setting_is_refused():
    import pytest

    from adapters.base.errors import AdapterError

    with pytest.raises(AdapterError):
        detection.settings({"detection": {"confidence": 2}})


def overlapping():
    # Two classes on nearly the same spot, and a third box elsewhere.
    boxes = np.array([[[10, 10, 50, 50], [12, 12, 52, 52], [80, 80, 90, 90]]], np.float32)
    scores = np.array([[0.9, 0.8, 0.7]], np.float32)
    return [("boxes", boxes), ("scores", scores), ("labels", np.array([[0, 1, 0]]))]


def test_overlaps_are_removed_within_a_class_or_across_classes():
    names = ["a", "b"]
    assert [b["label"] for b in read(overlapping(), labels=names, overlap=0.45)] == ["a", "b", "a"]
    across = read(overlapping(), labels=names, overlap=0.45, agnostic=True)
    assert [b["label"] for b in across] == ["a", "a"]
    assert len(read(overlapping(), labels=names, max_boxes=1)) == 1


def test_classes_can_be_kept_and_candidates_returned_whole():
    names = ["a", "b"]
    assert [b["label"] for b in read(overlapping(), labels=names, classes=[1])] == ["b"]
    # raw: nothing is removed, so the client can tune overlaps itself.
    raw = read(overlapping(), labels=names, raw=True, overlap=0.0, agnostic=True, confidence=0.5)
    assert len(raw) == 3 and [b["score"] for b in raw] == [0.9, 0.8, 0.7]


def test_the_new_settings_are_checked():
    import pytest

    from adapters.base.errors import AdapterError

    for bad in ({"max_boxes": 0}, {"classes": ["a"]}, {"agnostic": 1}, {"raw": "yes"}):
        with pytest.raises(AdapterError):
            detection.settings({"detection": bad})


def test_a_model_that_says_it_detects_is_flagged_in_its_signature(tmp_path):
    from adapters.onnx_runtime import signature

    assert signature.describe(detector(tmp_path / "d.onnx"))["detector"] is True
    assert signature.describe(detector(tmp_path / "s.onnx", task="segment"))["detector"] is False
