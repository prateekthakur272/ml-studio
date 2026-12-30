"""Running TFLite models: signature, the three modes, quantisation, camera, cache."""

import io
import json
import os
import shutil
import threading

import grpc
import numpy as np
import pytest
from pg_support import image_bytes, noise_png
from PIL import Image
from rpc import pb, pb_grpc
from test_playground_camera import FakeBackend, FakeCapture
from test_server import AUTH, TOKEN
from tflite_support import CUSTOM, FLOAT, INT8, MULTI, TEXT, UINT8, Builder

from adapters.base.errors import AdapterError
from adapters.tflite_format import ADAPTER, camera, runner, sessions
from services.common import ERROR_HEADER
from services.server import create_server

WEIGHTS = np.array([[8, -4, -4], [-4, 8, -4], [-4, -4, 8], [1, 1, 1]], np.float64)
BIAS = np.array([0, 0, 0, 0.5])
RED, BLUE = (250, 10, 10), (10, 10, 250)


def softmax(x):
    shifted = np.exp(x - x.max())
    return shifted / shifted.sum()


def expected_scores(pixels: np.ndarray) -> np.ndarray:
    """The float classifier, computed independently in numpy."""
    return softmax(WEIGHTS @ pixels.reshape(-1, 3).mean(axis=0) + BIAS)


def run(path, mode, options=None, image=b"", provider=""):
    return ADAPTER.run_inference(path, mode, json.dumps(options or {}), image, provider)


def fails(code, call):
    with pytest.raises(AdapterError) as error:
        call()
    assert error.value.code == code, str(error.value)
    return str(error.value)


def built(tmp_path, build, name="m.tflite") -> str:
    builder = Builder("test")
    inputs, outputs = build(builder)
    builder.save(tmp_path / name, inputs, outputs)
    return str(tmp_path / name)


def mean_model(tmp_path, dtype, scale, zero) -> str:
    """Image in, mean colour out, in the same quantisation: shows what was fed."""

    def build(b):
        x = b.tensor("image", [1, 4, 4, 3], dtype, quant=(scale, zero))
        axes = b.tensor("axes", [2], "int32", [1, 2])
        y = b.tensor("colour", [1, 3], dtype, quant=(scale, zero))
        b.op("MEAN", [x, axes], [y])
        return [x], [y]

    return built(tmp_path, build)


def stored(result) -> list:
    return result["outputs"][0]["first_values"]


def test_signatures():
    sig = ADAPTER.describe_model(FLOAT)
    assert sig["inputs"] == [
        {"name": "image", "dtype": "float32", "shape": [1, 32, 32, 3], "role_hint": "image"}
    ]
    assert sig["outputs"] == [{"name": "scores", "dtype": "float32", "shape": [1, 4]}]
    assert sig["suggested_mode"] == "image" and sig["providers"] == ["CPUExecutionProvider"]
    assert sig["image"] == {
        "input": "image",
        "layout": "NHWC",
        "channels": 3,
        "height": 32,
        "width": 32,
        "dtype": "float32",
    }
    assert sig["labels"]["count"] == 4 and sig["text"] is None
    assert sig["capabilities"] == {"image": True, "text": False, "camera": True, "tensors": True}
    quantised = ADAPTER.describe_model(INT8)
    assert quantised["image"]["dtype"] == "int8" and quantised["suggested_mode"] == "image"
    assert quantised["inputs"][0]["quantization"]["zero_point"] == -128
    multi = ADAPTER.describe_model(MULTI)
    assert multi["suggested_mode"] == "tensors" and multi["inputs"][0]["shape"] == [None, 4]
    words = ADAPTER.describe_model(TEXT)
    assert words["suggested_mode"] == "text"
    assert words["text"]["attention_mask"] == "attention_mask"
    assert words["text"]["labels"] == ["NEG", "POS"]
    assert words["text"]["tokenizer_path"].endswith("tokenizer.json")


@pytest.mark.parametrize("normalize,divide,shift", [(None, 255, 0), ("minus1_1", 127.5, 1)])
def test_image_mode_matches_numpy(normalize, divide, shift):
    png = noise_png((32, 32), seed=4)
    pixels = np.asarray(Image.open(io.BytesIO(png)), np.float64)
    options = {} if normalize is None else {"normalize": {"preset": normalize}}
    result = run(FLOAT, "image", options, png)
    np.testing.assert_allclose(stored(result), expected_scores(pixels / divide - shift), rtol=1e-4)
    prediction = result["predictions"][0]
    assert prediction["softmax_applied"] is False and prediction["output"] == "scores"
    assert result["inputs"] == [{"name": "image", "dtype": "float32", "shape": [1, 32, 32, 3]}]
    assert result["provider"] == "CPUExecutionProvider"
    assert set(result["timings_ms"]) == {"preprocess", "inference", "postprocess", "total"}
    json.dumps(result, allow_nan=False)


@pytest.mark.parametrize("colour,label", [(RED, "red"), (BLUE, "blue")])
def test_image_labels_and_the_int8_model_agrees(colour, label):
    png = image_bytes(color=colour)
    precise = run(FLOAT, "image", image=png)["predictions"][0]["top_k"][0]
    quantised = run(INT8, "image", image=png)
    top = quantised["predictions"][0]["top_k"][0]
    assert precise["label"] == top["label"] == label
    assert abs(precise["score"] - top["score"]) < 0.02
    assert quantised["predictions"][0]["softmax_applied"] is False
    assert quantised["outputs"][0]["dtype"] == "int8"  # summarised as stored
    assert any("shifted by -128" in note for note in quantised["notes"])
    assert any("dequantised" in note for note in quantised["notes"])


def test_what_quantised_image_inputs_receive(tmp_path):
    png = image_bytes(color=(200, 100, 0))
    unsigned = mean_model(tmp_path, "uint8", 1 / 128, 128)
    for options in ({}, {"normalize": {"preset": "unit"}}, {"normalize": {"preset": "none"}}):
        assert stored(run(unsigned, "image", options, png)) == [200, 100, 0]
    # minus1_1 is quantised from the normalised floats: round((p/127.5 - 1) * 128) + 128.
    got = run(unsigned, "image", {"normalize": {"preset": "minus1_1"}}, png)
    assert stored(got) == [201, 100, 0]
    (tmp_path / "s").mkdir()
    signed = mean_model(tmp_path / "s", "int8", 1 / 255, -128)
    assert stored(run(signed, "image", image=png)) == [72, -28, -128]
    assert stored(run(UINT8, "image", image=png)) == [200, 100, 0]


def test_image_errors():
    png = image_bytes()
    fails("INVALID_REQUEST", lambda: run(FLOAT, "image", image=b""))
    fails("INVALID_REQUEST", lambda: run(FLOAT, "image", image=b"not an image"))
    fails("INVALID_REQUEST", lambda: run(FLOAT, "image", {"input": "nope"}, png))
    fails("INVALID_REQUEST", lambda: run(FLOAT, "image", {"height": 64}, png))
    fails("INVALID_REQUEST", lambda: run(MULTI, "image", image=png))
    fails("INVALID_REQUEST", lambda: run(FLOAT, "video"))
    fails("INVALID_REQUEST", lambda: ADAPTER.run_inference(FLOAT, "image", "[", png, ""))


def test_provider_requests_are_noted():
    png = image_bytes()
    result = run(FLOAT, "image", image=png, provider="CoreMLExecutionProvider")
    assert result["provider"] == "CPUExecutionProvider" and "CPU" in result["notes"][0]


def test_tensors_mode_resizes_dynamic_inputs():
    for batch in (3, 1, 5, 3):
        spec = {"fill": "ones", "shape": [batch, 4]}
        result = run(MULTI, "tensors", {"inputs": {"x": spec, "y": spec}})
        total, scaled = result["outputs"]
        assert total["shape"] == [batch, 4] and stored(result)[:4] == [2, 2, 2, 2]
        assert scaled["first_values"][:4] == [1, 2, 3, 4]
    default = run(MULTI, "tensors")
    assert default["outputs"][0]["shape"] == [1, 4]
    fails("INVALID_REQUEST", lambda: run(MULTI, "tensors", {"inputs": {"z": {}}}))
    bad = {"inputs": {"x": {"fill": "ones", "shape": [2, 5]}}}
    fails("INVALID_REQUEST", lambda: run(MULTI, "tensors", bad))
    # x and y disagree on the batch: the interpreter refuses, and then recovers.
    uneven = {"inputs": {"x": {"shape": [2, 4]}, "y": {"shape": [3, 4]}}}
    fails("INVALID_REQUEST", lambda: run(MULTI, "tensors", uneven))
    assert run(MULTI, "tensors")["outputs"][0]["shape"] == [1, 4]


def test_quantised_values_in_tensors_mode(tmp_path):
    path = mean_model(tmp_path, "int8", 0.5, -10)
    cases = [
        ({"fill": "zeros"}, -10),  # a real zero is the zero point
        ({"fill": "ones"}, -8),
        ({"fill": "constant", "value": 2.0}, -6),  # a fraction-capable number is real
        ({"fill": "constant", "value": 2}, 2),  # an integer is the stored value
        ({"fill": "values", "values": np.full((1, 4, 4, 3), 3.0).tolist()}, -4),
        ({"fill": "values", "values": np.full((1, 4, 4, 3), 3).tolist()}, 3),
    ]
    for spec, expected in cases:
        result = run(path, "tensors", {"inputs": {"image": spec}})
        assert stored(result) == [expected] * 3, spec
    nan = '{"inputs": {"image": {"fill": "constant", "value": NaN}}}'
    fails("INVALID_REQUEST", lambda: ADAPTER.run_inference(path, "tensors", nan, b"", ""))


def test_text_mode():
    positive = run(TEXT, "text", {"text": "this movie was great"})
    negative = run(TEXT, "text", {"text": "terrible"})
    assert positive["predictions"][0]["top_k"][0]["label"] == "POS"
    assert negative["predictions"][0]["top_k"][0]["label"] == "NEG"
    assert positive["tokens"]["tokens"] == ["[CLS]", "this", "movie", "was", "great", "[SEP]"]
    assert [i["shape"] for i in positive["inputs"]] == [[1, 6], [1, 6]]
    ids = run(TEXT, "text", {"token_ids": [4, 5], "max_length": 8, "padding": "max_length"})
    assert ids["inputs"][0]["shape"] == [1, 8]
    fails("INVALID_REQUEST", lambda: run(TEXT, "text", {}))
    fails("INVALID_REQUEST", lambda: run(FLOAT, "text", {"text": "x"}))


def test_custom_operators_cannot_run():
    message = fails("UNSUPPORTED_FORMAT", lambda: ADAPTER.describe_model(CUSTOM))
    assert "MLStudioNoSuchOp" in message and "inspected" in message
    fails("UNSUPPORTED_FORMAT", lambda: run(CUSTOM, "tensors"))


def test_interpreters_are_cached_and_evicted(tmp_path):
    created = []

    def factory(path):
        created.append(path)
        return sessions._create(path)

    cache = sessions.InterpreterCache(factory=factory, check=lambda path: None)
    first = cache.get(FLOAT)
    assert cache.get(FLOAT) is first and len(created) == 1
    cache.get(MULTI)
    cache.get(FLOAT)
    cache.get(TEXT)  # evicts MULTI, the least recently used
    assert [key[0] for key in cache.keys()] == [FLOAT, TEXT]
    copy = str(shutil.copy(FLOAT, tmp_path / "copy.tflite"))
    before = cache.get(copy)
    os.utime(copy, ns=(1, 1))
    assert cache.get(copy) is not before


def test_concurrent_runs_share_one_interpreter():
    cache = sessions.InterpreterCache()
    failures = []

    def work(batch):
        try:
            for _ in range(20):
                options = {"inputs": {n: {"fill": "ones", "shape": [batch, 4]} for n in "xy"}}
                result = runner.run(MULTI, "tensors", json.dumps(options), cache=cache)
                assert result["outputs"][0]["shape"] == [batch, 4]
        except Exception as error:
            failures.append(error)

    threads = [threading.Thread(target=work, args=(b,)) for b in (1, 2, 3, 4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(30)
    assert not failures and len(cache.keys()) == 1


def test_a_model_that_kills_litert_is_refused(tmp_path):
    """A non-finite softmax beta trips a fatal check inside the native kernel."""

    def build(b):
        x = b.tensor("x", [1, 4], "int8", quant=(12 / 127, 0))
        y = b.tensor("y", [1, 4], "int8", quant=(1 / 256, -128))
        b.op("SOFTMAX", [x], [y])
        b.graph.operators[0].builtinOptions.beta = float("inf")
        return [x], [y]

    path = built(tmp_path, build)
    try:
        run(path, "tensors")
    except AdapterError as error:
        assert error.code == "ARTIFACT_CORRUPT", str(error)
        message = str(error)
    else:
        pytest.skip("this LiteRT build does not stop on that model, so there is nothing to refuse")
    assert "stopped unexpectedly" in message
    assert ADAPTER.inspect(path)["node_count"] == 1


def test_oversized_models_are_refused(monkeypatch):
    monkeypatch.setattr(sessions, "MAX_STATIC_BYTES", 8)
    fails("RESOURCE_EXHAUSTED", lambda: sessions.InterpreterCache().get(FLOAT))


# -- camera ---------------------------------------------------------------


def stream(backend, stop, options="{}", path=FLOAT):
    return ADAPTER.stream_camera(path, 0, options, "", 30.0, stop, backend=backend)


def test_camera_stream():
    backend, stop = FakeBackend(), threading.Event()
    frames = stream(backend, stop)
    for _ in range(3):
        frame = next(frames)
        assert frame["jpeg"][:2] == b"\xff\xd8"
        assert set(frame["result"]) == {"provider", "timings_ms", "predictions"}
        assert frame["result"]["predictions"][0]["top_k"][0]["label"] == "red"
    stop.set()
    assert list(frames) == [] and backend.capture.released.is_set()


def test_camera_frame_errors_and_a_dead_camera(monkeypatch):
    capture = FakeCapture()
    stop = threading.Event()
    frames = stream(FakeBackend(capture), stop)
    next(frames)
    capture.bad.set()
    assert any("error" in next(frames) for _ in range(5))
    capture.bad.clear()
    frames.close()
    assert capture.released.is_set()
    monkeypatch.setattr(camera.camera, "MAX_READ_FAILURES", 3)
    dead = FakeCapture()
    dead.dead.set()
    fails("DEVICE_UNAVAILABLE", lambda: list(stream(FakeBackend(dead), threading.Event())))
    assert dead.released.is_set()


def test_bad_camera_options_fail_before_the_camera_opens():
    backend = FakeBackend()
    fails("INVALID_REQUEST", lambda: next(stream(backend, threading.Event(), '{"resize": "x"}')))
    fails("INVALID_REQUEST", lambda: next(stream(backend, threading.Event(), path=TEXT)))
    assert backend.opened == []


# -- over RPC ---------------------------------------------------------------


def test_playground_over_rpc():
    backend = FakeBackend()
    server, tasks, port = create_server("127.0.0.1:0", TOKEN, camera_backend=backend)
    server.start()

    try:
        with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
            stub = pb_grpc.RuntimeServiceStub(channel)
            described = stub.DescribeModel(
                pb.DescribeModelRequest(path=INT8), metadata=AUTH, timeout=30
            )
            assert json.loads(described.signature_json)["suggested_mode"] == "image"
            ran = stub.RunInference(
                pb.RunInferenceRequest(path=INT8, mode="image", image=image_bytes(color=RED)),
                metadata=AUTH,
                timeout=30,
            )
            assert json.loads(ran.result_json)["predictions"][0]["top_k"][0]["label"] == "red"
            frames = stub.StreamCamera(
                pb.StreamCameraRequest(path=FLOAT, max_fps=30), metadata=AUTH, timeout=30
            )
            first = next(iter(frames))
            assert first.jpeg and json.loads(first.result_json)["predictions"]
            frames.cancel()
            assert backend.capture.released.wait(10)
            with pytest.raises(grpc.RpcError) as error:
                stub.DescribeModel(pb.DescribeModelRequest(path=CUSTOM), metadata=AUTH, timeout=30)
            assert (ERROR_HEADER, "UNSUPPORTED_FORMAT") in error.value.trailing_metadata()
    finally:
        tasks.cancel_all()
        server.stop(grace=None)
