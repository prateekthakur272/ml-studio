"""Cameras: listing and a live preview-and-predict stream.

The capture backend is injectable so tests use a fake camera. The OpenCV
backend imports `cv2` only when used, probes with short timeouts and never
raises for a missing camera or a denied permission.
"""

import io
import threading
import time
from collections.abc import Iterator
from typing import Protocol

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import runner
from adapters.onnx_runtime.common import (
    DEFAULT_FPS,
    MAX_FPS,
    PREVIEW_QUALITY,
    PREVIEW_SIDE,
    as_int,
    parse_options,
    top_k_option,
)
from adapters.onnx_runtime.sessions import CACHE, SessionCache

PROBE_INDICES = range(5)
PROBE_TIMEOUT = 3.0
OPEN_TIMEOUT = 8.0
MAX_READ_FAILURES = 100
PERMISSION_HINT = (
    "Camera access may have been denied. Allow it in System Settings > Privacy & Security > Camera."
)


class Capture(Protocol):
    def read(self) -> np.ndarray | None:
        """The next BGR frame (H x W x 3, uint8), or None when none arrived."""

    def release(self) -> None: ...


class Backend(Protocol):
    def list_cameras(self) -> tuple[list[dict], str]:
        """`(cameras, problem)`; `problem` is empty when cameras were found."""

    def open(self, index: int) -> Capture:
        """Opens a camera or raises AdapterError (DEVICE_UNAVAILABLE, DEPENDENCY_MISSING)."""


def _within(timeout: float, function, *args):
    """Runs `function` in a daemon thread. Returns `(finished, value)`; waits at most `timeout`."""
    box: dict = {}

    def target():
        try:
            box["value"] = function(*args)
        except Exception as error:
            box["error"] = error

    thread = threading.Thread(target=target, daemon=True, name="camera-probe")
    thread.start()
    thread.join(timeout)
    if thread.is_alive():
        return False, None
    if "error" in box:
        return True, None
    return True, box.get("value")


class OpenCvCapture:
    def __init__(self, handle):
        self._handle = handle

    def read(self):
        ok, frame = self._handle.read()
        return frame if ok and frame is not None else None

    def release(self) -> None:
        self._handle.release()


class OpenCvBackend:
    @staticmethod
    def _cv2():
        try:
            import cv2
        except ImportError:
            return None
        return cv2

    def _probe(self, cv2, index: int) -> bool:
        handle = cv2.VideoCapture(index)
        try:
            if not handle.isOpened():
                return False
            ok, frame = handle.read()
            return bool(ok and frame is not None)
        finally:
            handle.release()

    def list_cameras(self) -> tuple[list[dict], str]:
        cv2 = self._cv2()
        if cv2 is None:
            return [], "The camera package is not installed in the worker."
        found: list[dict] = []
        for index in PROBE_INDICES:
            finished, usable = _within(PROBE_TIMEOUT, self._probe, cv2, index)
            if not finished:
                if found:
                    break
                return [], "Looking for cameras timed out. " + PERMISSION_HINT
            if usable:
                found.append({"index": index, "name": f"Camera {index}"})
        if found:
            return found, ""
        return [], (
            "No camera could be opened. Connect one, and allow camera access in "
            "System Settings > Privacy & Security > Camera."
        )

    def open(self, index: int) -> Capture:
        cv2 = self._cv2()
        if cv2 is None:
            raise AdapterError(
                "DEPENDENCY_MISSING", "The camera package is not installed in the worker."
            )

        def create():
            handle = cv2.VideoCapture(index)
            if not handle.isOpened():
                handle.release()
                return None
            try:
                handle.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            except Exception:
                pass
            return handle

        finished, handle = _within(OPEN_TIMEOUT, create)
        if not finished or handle is None:
            raise AdapterError(
                "DEVICE_UNAVAILABLE", f"Camera {index} could not be opened. {PERMISSION_HINT}"
            )
        return OpenCvCapture(handle)


def list_cameras(backend: Backend | None = None) -> tuple[list[dict], str]:
    """Cameras the worker can open, or why none. Never raises for missing hardware."""
    try:
        return (backend or OpenCvBackend()).list_cameras()
    except Exception:
        return [], "Cameras could not be listed. " + PERMISSION_HINT


class _Latest:
    """Reads frames continuously and keeps only the newest one."""

    def __init__(self, capture: Capture, halt: threading.Event):
        self._capture = capture
        self._halt = halt
        self._condition = threading.Condition()
        self._frame: np.ndarray | None = None
        self.sequence = 0
        self.failed = False
        self.thread = threading.Thread(target=self._loop, daemon=True, name="camera-reader")

    def _loop(self) -> None:
        failures = 0
        while not self._halt.is_set():
            try:
                frame = self._capture.read()
            except Exception:
                frame = None
            if frame is None:
                failures += 1
                if failures >= MAX_READ_FAILURES:
                    break
                self._halt.wait(0.05)
                continue
            failures = 0
            with self._condition:
                self._frame = frame
                self.sequence += 1
                self._condition.notify_all()
        with self._condition:
            self.failed = not self._halt.is_set()
            self._condition.notify_all()

    def next(self, after: int, stop: threading.Event, timeout: float = 0.1):
        """The newest frame newer than `after`, or None if stopped or the camera died."""
        with self._condition:
            while self.sequence <= after:
                if stop.is_set() or self.failed:
                    return None
                self._condition.wait(timeout)
            return self._frame, self.sequence


def _preview(pil) -> bytes:
    small = pil.copy()
    small.thumbnail((PREVIEW_SIDE, PREVIEW_SIDE))
    buffer = io.BytesIO()
    small.save(buffer, "JPEG", quality=PREVIEW_QUALITY)
    return buffer.getvalue()


def _to_pil(frame: np.ndarray):
    from PIL import Image

    if frame.ndim == 3 and frame.shape[2] >= 3:
        return Image.fromarray(np.ascontiguousarray(frame[:, :, 2::-1]))
    return Image.fromarray(np.ascontiguousarray(frame.reshape(frame.shape[:2]))).convert("RGB")


def _fps(max_fps) -> float:
    try:
        value = float(max_fps)
    except (TypeError, ValueError):
        return DEFAULT_FPS
    if not value > 0:  # also catches NaN
        return DEFAULT_FPS
    return min(value, MAX_FPS)


def _validate(loaded, options, top_k, labels) -> None:
    """Runs a synthetic frame so bad options fail the call instead of every frame."""
    from PIL import Image

    probe = Image.new("RGB", (64, 48), (90, 120, 150))
    runner.run_image(loaded, options, probe, top_k, labels, True)


def stream(
    path: str,
    camera_index: int,
    options_json,
    provider: str,
    max_fps: float,
    stop: threading.Event,
    backend: Backend | None = None,
    cache: SessionCache | None = None,
) -> Iterator[dict]:
    """Yields `{"jpeg", "result", "timestamp_unix_ms"}` or `{"error", ...}` until `stop`."""
    options = parse_options(options_json)
    top_k = top_k_option(options)
    index = as_int(camera_index, "camera_index", 0, 63)
    interval = 1.0 / _fps(max_fps)
    loaded = (cache or CACHE).get(path, provider)
    labels = runner._labels(options, runner._labels_file(path))
    _validate(loaded, options, top_k, labels)
    if stop.is_set():
        return
    capture = (backend or OpenCvBackend()).open(index)
    halt = threading.Event()
    latest = _Latest(capture, halt)
    try:
        latest.thread.start()
        seen = 0
        while not stop.is_set():
            got = latest.next(seen, stop)
            if got is None:
                if stop.is_set():
                    return
                raise AdapterError("DEVICE_UNAVAILABLE", "The camera stopped delivering frames.")
            frame, seen = got
            began = time.monotonic()
            stamp = int(time.time() * 1000)
            try:
                pil = _to_pil(frame)
                result = runner.run_image(
                    loaded, options, pil, top_k, labels, True, started=time.perf_counter()
                )
                yield {"jpeg": _preview(pil), "result": result, "timestamp_unix_ms": stamp}
            except AdapterError as error:
                yield {"error": str(error), "timestamp_unix_ms": stamp}
            except Exception as error:
                yield {
                    "error": f"The frame could not be processed ({type(error).__name__}).",
                    "timestamp_unix_ms": stamp,
                }
            stop.wait(max(0.0, began + interval - time.monotonic()))
    finally:
        halt.set()
        if latest.thread.is_alive():
            latest.thread.join(2.0)
        try:
            capture.release()
        except Exception:
            pass
