import base64
import json

import numpy as np
from pg_support import NCHW, noise_png

from adapters.onnx_runtime import outputs, runner


def decode(block):
    data = np.frombuffer(base64.b64decode(block["f32_base64"]), dtype="<f4")
    return data.reshape(block["shape"])


def test_raw_outputs_are_only_sent_when_asked():
    plain = runner.run(str(NCHW), "image", "{}", noise_png(), "")
    assert "raw_outputs" not in plain
    asked = runner.run(str(NCHW), "image", json.dumps({"raw_outputs": True}), noise_png(), "")
    assert len(asked["raw_outputs"]) == len(asked["outputs"])


def test_raw_outputs_hold_the_whole_tensor_exactly():
    result = runner.run(str(NCHW), "image", json.dumps({"raw_outputs": True}), noise_png(), "")
    block = result["raw_outputs"][0]
    shown = result["outputs"][0]
    assert block["name"] == shown["name"]
    assert block["shape"] == shown["shape"]
    values = decode(block).reshape(-1)
    head = [float(v) for v in shown["first_values"]]
    assert np.allclose(values[: len(head)], head, rtol=1e-6, atol=1e-7)
    # The same input twice gives the same numbers (so a diff of two runs is meaningful).
    again = runner.run(str(NCHW), "image", json.dumps({"raw_outputs": True}), noise_png(), "")
    assert np.array_equal(decode(again["raw_outputs"][0]), decode(block))


def test_large_and_non_numeric_outputs_are_named_not_sent(monkeypatch):
    monkeypatch.setattr(outputs, "RAW_LIMIT", 4)
    blocks = outputs.raw_outputs(
        [
            ("big", np.zeros(10, dtype=np.float32)),
            ("small", np.arange(3, dtype=np.int64)),
            ("text", np.array(["a"], dtype=object)),
        ]
    )
    assert blocks[0]["omitted"].startswith("larger than") and "f32_base64" not in blocks[0]
    assert blocks[1]["dtype"] == "int64"
    assert list(decode(blocks[1])) == [0.0, 1.0, 2.0]
    assert blocks[2]["omitted"] == "not a numeric tensor"
