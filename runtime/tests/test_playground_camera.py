import io
import threading
import time

import grpc
import numpy as np
import pytest
from mlstudio.runtime.v1 import runtime_pb2 as pb
from mlstudio.runtime.v1 import runtime_pb2_grpc as pb_grpc
from pg_support import NCHW, NHWC
from PIL import Image
from test_server import AUTH, TOKEN

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import camera
from adapters.onnx_runtime.sessions import SessionCache
from worker.server import ERROR_HEADER, create_server


class FakeCapture:
    """A camera that paces frames and records what the worker did to it."""

    def __init__(self, period=0.01, size=(80, 60)):
        self.period = period
        self.size = size
        self.reads = 0
        self.released = threading.Event()
        self.bad = threading.Event()  # while set, frames are malformed
        self.dead = threading.Event()  # while set, no frames arrive

    def read(self):
        time.sleep(self.period)
        if self.dead.is_set():
            return None
        self.reads += 1
        if self.bad.is_set():
            return np.zeros((0, 0, 3), np.uint8)
        frame = np.zeros((self.size[1], self.size[0], 3), np.uint8)
        frame[:, :, 2] = 200  # BGR: a red frame
        frame[:, :, 0] = self.reads % 256
        return frame

    def release(self):
        self.released.set()


class FakeBackend:
    def __init__(self, capture=None, cameras=None, problem="", error=None):
        self.capture = capture or FakeCapture()
        self.cameras = cameras if cameras is not None else [{"index": 0, "name": "Fake camera"}]
        self.problem = problem
        self.error = error
        self.opened = []

    def list_cameras(self):
        return self.cameras, self.problem

    def open(self, index):
        self.opened.append(index)
        if self.error:
            raise self.error
        return self.capture


def frames(backend, stop=None, fps=50, options="{}", path=NCHW, cache=None):
    stop = stop or threading.Event()
    return stop, camera.stream(
        str(path), 0, options, "", fps, stop, backend, cache or SessionCache()
    )


def test_frames_arrive_with_preview_and_compact_result():
    backend = FakeBackend()
    stop, stream = frames(backend)
    frame = next(stream)
    stop.set()
    list(stream)
    assert set(frame) == {"jpeg", "result", "timestamp_unix_ms"}
    preview = Image.open(io.BytesIO(frame["jpeg"]))
    assert preview.format == "JPEG" and preview.size == (80, 60)
    assert set(frame["result"]) == {"provider", "timings_ms", "predictions"}
    assert frame["result"]["predictions"][0]["kind"] == "classification"
    assert abs(frame["timestamp_unix_ms"] - time.time() * 1000) < 5000
    red = np.asarray(preview.convert("RGB"))[30, 40]
    assert red[0] > 150 and red[2] < 80  # BGR input was shown as RGB


def test_preview_is_limited_to_640_pixels():
    backend = FakeBackend(FakeCapture(size=(1280, 720)))
    stop, stream = frames(backend)
    frame = next(stream)
    stop.set()
    list(stream)
    assert Image.open(io.BytesIO(frame["jpeg"])).size == (640, 360)


def test_frame_rate_is_capped():
    backend = FakeBackend()
    stop, stream = frames(backend, fps=5)
    stamps = []
    deadline = time.monotonic() + 1.3
    for frame in stream:
        stamps.append(frame["timestamp_unix_ms"])
        if time.monotonic() > deadline:
            stop.set()
    assert 3 <= len(stamps) <= 8
    gaps = np.diff(stamps)
    assert gaps.min() >= 150  # 5 fps is at most one frame per 200 ms (small timer slack)
    assert backend.capture.reads > len(stamps) * 3  # the camera kept running; frames were dropped


def test_fps_limits():
    assert camera._fps(0) == 10.0 and camera._fps(-3) == 10.0 and camera._fps(float("nan")) == 10.0
    assert camera._fps(100) == 30.0 and camera._fps(12.5) == 12.5 and camera._fps("x") == 10.0


def test_latest_frame_wins_for_a_slow_consumer():
    backend = FakeBackend(FakeCapture(period=0.005))
    stop, stream = frames(backend, fps=30)
    first = next(stream)
    time.sleep(0.5)  # a slow client: many camera frames pass
    second = next(stream)
    stop.set()
    list(stream)
    assert second["timestamp_unix_ms"] - first["timestamp_unix_ms"] >= 500
    assert backend.capture.reads > 50  # but only the newest was processed, no backlog


def test_camera_is_released_when_stopped_and_when_closed():
    backend = FakeBackend()
    stop, stream = frames(backend)
    next(stream)
    stop.set()
    assert list(stream) == [] and backend.capture.released.is_set()

    backend = FakeBackend()
    _, stream = frames(backend)
    next(stream)
    stream.close()  # the consumer walked away
    assert backend.capture.released.is_set()


def test_camera_is_released_on_error():
    backend = FakeBackend()
    backend.capture.dead.set()
    _, stream = frames(backend)
    camera.MAX_READ_FAILURES, saved = 3, camera.MAX_READ_FAILURES
    try:
        with pytest.raises(AdapterError) as error:
            next(stream)
    finally:
        camera.MAX_READ_FAILURES = saved
    assert error.value.code == "DEVICE_UNAVAILABLE"
    assert backend.capture.released.is_set()


def test_a_bad_frame_does_not_end_the_stream():
    backend = FakeBackend()
    stop, stream = frames(backend, fps=30)
    assert "jpeg" in next(stream)
    backend.capture.bad.set()
    seen = next(stream)
    while "error" not in seen:
        seen = next(stream)  # frames already in flight may still be good
    assert seen["error"] and "jpeg" not in seen
    backend.capture.bad.clear()
    recovered = next(stream)
    while "jpeg" not in recovered:
        recovered = next(stream)
    stop.set()
    list(stream)
    assert backend.capture.released.is_set()


def test_bad_options_fail_before_the_camera_is_opened():
    backend = FakeBackend()
    _, stream = frames(backend, options='{"resize": "zoom"}')
    with pytest.raises(AdapterError) as error:
        next(stream)
    assert error.value.code == "INVALID_REQUEST" and backend.opened == []


def test_model_without_an_image_input_fails_early(tmp_path):
    from pg_support import MULTI

    backend = FakeBackend()
    _, stream = frames(backend, path=MULTI)
    with pytest.raises(AdapterError) as error:
        next(stream)
    assert error.value.code == "INVALID_REQUEST" and backend.opened == []


def test_open_failure_is_reported():
    backend = FakeBackend(error=AdapterError("DEVICE_UNAVAILABLE", "Camera 0 could not be opened."))
    _, stream = frames(backend)
    with pytest.raises(AdapterError) as error:
        next(stream)
    assert error.value.code == "DEVICE_UNAVAILABLE"


def test_camera_index_is_validated():
    for index in (-1, 100, "x"):
        with pytest.raises(AdapterError):
            next(camera.stream(str(NCHW), index, "{}", "", 5, threading.Event(), FakeBackend()))


def test_uint8_model_streams_too():
    backend = FakeBackend()
    stop, stream = frames(backend, path=NHWC)
    assert "jpeg" in next(stream)
    stop.set()
    list(stream)


# Listing ---------------------------------------------------------------------


def test_listing_with_a_fake_backend():
    assert camera.list_cameras(FakeBackend()) == ([{"index": 0, "name": "Fake camera"}], "")
    assert camera.list_cameras(FakeBackend(cameras=[], problem="none here")) == ([], "none here")


def test_listing_never_raises():
    class Broken:
        def list_cameras(self):
            raise RuntimeError("driver exploded")

    cameras, problem = camera.list_cameras(Broken())
    assert cameras == [] and "Privacy & Security" in problem


def test_missing_opencv_gives_a_helpful_problem(monkeypatch):
    monkeypatch.setattr(camera.OpenCvBackend, "_cv2", staticmethod(lambda: None))
    cameras, problem = camera.list_cameras()
    assert cameras == [] and "not installed" in problem
    with pytest.raises(AdapterError) as error:
        camera.OpenCvBackend().open(0)
    assert error.value.code == "DEPENDENCY_MISSING"


class FakeCv2:
    """Stands in for cv2: `opened` indexes work, `hang` indexes block."""

    CAP_PROP_BUFFERSIZE = 38

    def __init__(self, opened=(), hang=()):
        self.opened, self.hang = set(opened), set(hang)
        self.handles = []

        outer = self

        class VideoCapture:
            def __init__(self, index):
                if index in outer.hang:
                    time.sleep(1.0)
                self.index = index
                self.released = False
                outer.handles.append(self)

            def isOpened(self):
                return self.index in outer.opened

            def read(self):
                return self.index in outer.opened, np.zeros((4, 4, 3), np.uint8)

            def set(self, *args):
                return True

            def release(self):
                self.released = True

        self.VideoCapture = VideoCapture


def backend_with(monkeypatch, fake):
    monkeypatch.setattr(camera.OpenCvBackend, "_cv2", staticmethod(lambda: fake))
    return camera.OpenCvBackend()


def test_opencv_listing_finds_indexes_and_releases_probes(monkeypatch):
    fake = FakeCv2(opened=(0, 2))
    cameras, problem = backend_with(monkeypatch, fake).list_cameras()
    assert [c["index"] for c in cameras] == [0, 2] and problem == ""
    assert cameras[0]["name"] == "Camera 0"
    assert len(fake.handles) == 5 and all(h.released for h in fake.handles)


def test_opencv_listing_without_cameras_explains(monkeypatch):
    cameras, problem = backend_with(monkeypatch, FakeCv2()).list_cameras()
    assert cameras == [] and "System Settings" in problem and "Camera" in problem


def test_opencv_listing_survives_a_hanging_probe(monkeypatch):
    monkeypatch.setattr(camera, "PROBE_TIMEOUT", 0.1)
    started = time.monotonic()
    cameras, problem = backend_with(monkeypatch, FakeCv2(opened=(0,), hang=(0,))).list_cameras()
    assert time.monotonic() - started < 0.8
    assert cameras == [] and "timed out" in problem


def test_opencv_open_failure_and_success(monkeypatch):
    backend = backend_with(monkeypatch, FakeCv2(opened=(1,)))
    with pytest.raises(AdapterError) as error:
        backend.open(0)
    assert error.value.code == "DEVICE_UNAVAILABLE" and "System Settings" in str(error.value)
    capture = backend.open(1)
    assert capture.read().shape == (4, 4, 3)
    capture.release()


def test_opencv_open_times_out(monkeypatch):
    monkeypatch.setattr(camera, "OPEN_TIMEOUT", 0.1)
    with pytest.raises(AdapterError) as error:
        backend_with(monkeypatch, FakeCv2(opened=(0,), hang=(0,))).open(0)
    assert error.value.code == "DEVICE_UNAVAILABLE"


# RPC -------------------------------------------------------------------------


@pytest.fixture
def camera_stub():
    holder = {}

    def make(backend):
        server, tasks, port = create_server("127.0.0.1:0", TOKEN, camera_backend=backend)
        server.start()
        channel = grpc.insecure_channel(f"127.0.0.1:{port}")
        holder["items"] = (server, tasks, channel)
        return pb_grpc.RuntimeServiceStub(channel)

    yield make
    if "items" in holder:
        server, tasks, channel = holder["items"]
        channel.close()
        tasks.cancel_all()
        server.stop(grace=None)


def stream_request(path=NCHW, fps=50, options=b"{}"):
    return pb.StreamCameraRequest(path=str(path), camera_index=0, options_json=options, max_fps=fps)


def test_list_cameras_rpc(camera_stub):
    stub = camera_stub(FakeBackend())
    response = stub.ListCameras(pb.ListCamerasRequest(), metadata=AUTH, timeout=10)
    assert [(c.index, c.name) for c in response.cameras] == [
        (0, "Fake camera")
    ] and not response.problem
    stub = camera_stub(FakeBackend(cameras=[], problem="No camera was found."))
    response = stub.ListCameras(pb.ListCamerasRequest(), metadata=AUTH, timeout=10)
    assert list(response.cameras) == [] and response.problem == "No camera was found."


def test_stream_rpc_delivers_frames_and_releases_on_cancel(camera_stub):
    backend = FakeBackend()
    stub = camera_stub(backend)
    call = stub.StreamCamera(stream_request(), metadata=AUTH, timeout=30)
    received = [next(call) for _ in range(3)]
    assert all(f.jpeg and f.result_json and f.timestamp_unix_ms and not f.error for f in received)
    call.cancel()
    assert backend.capture.released.wait(5), "the camera was not released after cancel"
    reads = backend.capture.reads
    time.sleep(0.2)
    assert backend.capture.reads - reads <= 2  # the reader stopped


def test_stream_rpc_reports_frame_errors_and_continues(camera_stub):
    backend = FakeBackend()
    stub = camera_stub(backend)
    call = stub.StreamCamera(stream_request(fps=30), metadata=AUTH, timeout=30)
    assert next(call).jpeg
    backend.capture.bad.set()
    frame = next(call)
    while not frame.error:
        frame = next(call)
    assert frame.jpeg == b"" and frame.result_json == ""
    backend.capture.bad.clear()
    frame = next(call)
    while not frame.jpeg:
        frame = next(call)
    call.cancel()


@pytest.mark.parametrize(
    ("backend", "code", "status"),
    [
        (
            FakeBackend(error=AdapterError("DEVICE_UNAVAILABLE", "no camera")),
            "DEVICE_UNAVAILABLE",
            grpc.StatusCode.FAILED_PRECONDITION,
        ),
        (
            FakeBackend(error=AdapterError("DEPENDENCY_MISSING", "no cv2")),
            "DEPENDENCY_MISSING",
            grpc.StatusCode.FAILED_PRECONDITION,
        ),
    ],
)
def test_stream_rpc_error_codes(camera_stub, backend, code, status):
    stub = camera_stub(backend)
    with pytest.raises(grpc.RpcError) as error:
        list(stub.StreamCamera(stream_request(), metadata=AUTH, timeout=30))
    assert error.value.code() == status
    assert (ERROR_HEADER, code) in error.value.trailing_metadata()


def test_stream_rpc_bad_options_and_missing_model(camera_stub):
    stub = camera_stub(FakeBackend())
    with pytest.raises(grpc.RpcError) as error:
        list(stub.StreamCamera(stream_request(options=b"{bad"), metadata=AUTH, timeout=30))
    assert (ERROR_HEADER, "INVALID_REQUEST") in error.value.trailing_metadata()
    with pytest.raises(grpc.RpcError) as error:
        list(stub.StreamCamera(stream_request(path="/nope/m.onnx"), metadata=AUTH, timeout=30))
    assert (ERROR_HEADER, "ARTIFACT_NOT_FOUND") in error.value.trailing_metadata()
