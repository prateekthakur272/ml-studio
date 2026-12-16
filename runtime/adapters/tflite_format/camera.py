"""StreamCamera for TFLite: the ONNX playground's capture pieces, this runner."""

import threading
import time
from collections.abc import Iterator

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import camera
from adapters.onnx_runtime import runner as onnx_runner
from adapters.onnx_runtime.common import as_int, parse_options, top_k_option
from adapters.tflite_format import runner
from adapters.tflite_format.sessions import CACHE, InterpreterCache


def stream(
    path: str,
    camera_index: int,
    options_json,
    provider: str,
    max_fps: float,
    stop: threading.Event,
    backend: camera.Backend | None = None,
    cache: InterpreterCache | None = None,
) -> Iterator[dict]:
    """Yields `{"jpeg", "result", "timestamp_unix_ms"}` or `{"error", ...}` until `stop`."""
    from PIL import Image

    options = options_json if isinstance(options_json, dict) else parse_options(options_json)
    top_k = top_k_option(options)
    index = as_int(camera_index, "camera_index", 0, 63)
    interval = 1.0 / camera._fps(max_fps)
    loaded = (cache or CACHE).get(path)
    labels = onnx_runner._labels(options, onnx_runner._labels_file(path))

    def predict(picture) -> dict:
        return runner.run_image(loaded, options, picture, top_k, labels, True, provider)

    # A synthetic frame first, so bad options fail the call and not every frame.
    predict(Image.new("RGB", (64, 48), (90, 120, 150)))
    if stop.is_set():
        return
    capture = (backend or camera.OpenCvBackend()).open(index)
    halt = threading.Event()
    latest = camera._Latest(capture, halt)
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
                picture = camera._to_pil(frame)
                result = predict(picture)
                yield {
                    "jpeg": camera._preview(picture),
                    "result": result,
                    "timestamp_unix_ms": stamp,
                }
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
