"""Scores against values worked out by hand, on tiny models and datasets."""

import json

import numpy as np
import onnx
from onnx import TensorProto, helper
from PIL import Image

from adapters.evaluation import classification, detection, evaluate


def test_classification_scores():
    truth = np.array([0, 0, 1, 1])
    probabilities = np.array([[0.9, 0.1], [0.4, 0.6], [0.2, 0.8], [0.3, 0.7]])
    found = classification.scores(truth, probabilities, ["a", "b"])
    assert found["metrics"]["accuracy"] == 0.75
    assert found["confusion"]["matrix"] == [[1, 1], [0, 2]]
    a, b = found["classes"]
    assert (a["precision"], a["recall"]) == (1.0, 0.5)
    assert (b["precision"], b["recall"], b["ap"]) == (round(2 / 3, 6), 1.0, 1.0)


def test_detection_scores_perfect_missed_and_false():
    truth = [(0, 1.0, 0, 0, 10, 10), (1, 1.0, 20, 20, 40, 40)]
    found = detection.scores([(truth, [(0, 0.9, 0, 0, 10, 10)])], ["a", "b"], 0.25)
    assert found["metrics"]["map50"] == 0.5
    assert (found["metrics"]["precision"], found["metrics"]["recall"]) == (1.0, 0.5)
    # b was there and nothing was predicted.
    assert found["confusion"]["matrix"][1][2] == 1
    wrong = detection.scores([(truth, [(1, 0.9, 0, 0, 10, 10)])], ["a", "b"], 0.25)
    assert wrong["metrics"]["map50"] == 0.0 and wrong["confusion"]["matrix"][0][1] == 1


def constant_model(path, value, names):
    value = np.array(value, np.float32)
    graph = helper.make_graph(
        [helper.make_node("Constant", [], ["out"], value=onnx.numpy_helper.from_array(value))],
        "g",
        [helper.make_tensor_value_info("images", TensorProto.FLOAT, [1, 3, 32, 32])],
        [helper.make_tensor_value_info("out", TensorProto.FLOAT, list(value.shape))],
    )
    model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
    model.ir_version = 9
    helper.set_model_props(model, {"names": str(dict(enumerate(names)))})
    onnx.save(model, path)
    return str(path)


def test_a_classification_run_maps_classes_by_name(tmp_path):
    for label in ("cat", "dog"):
        (tmp_path / "data" / label).mkdir(parents=True)
        Image.new("RGB", (32, 32)).save(tmp_path / "data" / label / "a.png")
    # The model lists its classes the other way round and always says "dog".
    model = constant_model(tmp_path / "m.onnx", [[5.0, 0.0]], ["dog", "cat"])
    seen = []
    config = {"model": model, "dataset": str(tmp_path / "data"), "output": str(tmp_path / "r.json")}
    output = evaluate(config, progress=seen.append)
    result = json.loads(output.read_text())
    assert result["evaluated"] == 2 and result["metrics"]["accuracy"] == 0.5
    assert result["samples"][0]["truth"] == "cat" and not result["samples"][0]["correct"]
    assert seen and evaluate(config, cancelled=lambda: True) is None


def test_a_detection_run(tmp_path):
    data = tmp_path / "data"
    (data / "images").mkdir(parents=True)
    (data / "labels").mkdir()
    Image.new("RGB", (32, 32)).save(data / "images" / "a.png")
    (data / "labels" / "a.txt").write_text("0 0.5 0.5 0.5 0.5\n")
    (data / "data.yaml").write_text("names: [cat]\n")
    model = constant_model(tmp_path / "d.onnx", [[[8, 8, 24, 24, 0.9, 0]]], ["cat"])
    onnx_model = onnx.load(model)
    helper.set_model_props(onnx_model, {"names": "{0: 'cat'}", "task": "detect"})
    onnx.save(onnx_model, model)
    config = {"model": model, "dataset": str(data), "output": str(tmp_path / "r.json"),
              "options": {"detection": {"layout": "rows6"}}}  # fmt: skip
    result = json.loads(evaluate(config).read_text())
    assert result["metrics"]["map50"] == 1.0 and result["metrics"]["map"] == 1.0
    assert result["samples"][0]["correct_boxes"] == 1


def _two_class_folder(tmp_path, per_class=1):
    for label in ("cat", "dog"):
        (tmp_path / "data" / label).mkdir(parents=True)
        for n in range(per_class):
            Image.new("RGB", (32, 32)).save(tmp_path / "data" / label / f"{n}.png")
    return {
        "model": constant_model(tmp_path / "m.onnx", [[5.0, 0.0]], ["dog", "cat"]),
        "dataset": str(tmp_path / "data"),
        "output": str(tmp_path / "r.json"),
    }


def test_one_failing_sample_is_skipped_and_reported(tmp_path, monkeypatch):
    from adapters import evaluation
    from adapters.base.errors import AdapterError

    config = _two_class_folder(tmp_path, per_class=3)
    real = evaluation._Classification.add
    calls = []

    def flaky(self, index, sample, picture):
        calls.append(index)
        if len(calls) == 4:
            raise AdapterError("INFERENCE_FAILED", "boom")
        return real(self, index, sample, picture)

    monkeypatch.setattr(evaluation._Classification, "add", flaky)
    result = json.loads(evaluate(config).read_text())
    assert result["evaluated"] == 5 and result["skipped"] == 1
    assert any("boom" in note for note in result["notes"])


def test_a_run_that_never_works_fails_instead_of_skipping_everything(tmp_path, monkeypatch):
    import pytest

    from adapters import evaluation
    from adapters.base.errors import AdapterError

    config = _two_class_folder(tmp_path, per_class=5)

    def broken(self, index, sample, picture):
        raise AdapterError("INFERENCE_FAILED", "always")

    monkeypatch.setattr(evaluation._Classification, "add", broken)
    with pytest.raises(AdapterError, match="always"):
        evaluate(config)


def test_a_failed_write_leaves_no_temporary_file(tmp_path, monkeypatch):
    import pytest

    config = _two_class_folder(tmp_path)
    monkeypatch.setattr(json, "dump", lambda *a, **k: (_ for _ in ()).throw(OSError("disk full")))
    with pytest.raises(OSError):
        evaluate(config)
    assert not list(tmp_path.glob("*.part")) and not (tmp_path / "r.json").exists()
