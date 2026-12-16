"""ONNX Runtime adapter for the model playground (docs/architecture/playground.md).

Nothing heavy is imported here: onnxruntime, numpy, Pillow, tokenizers and
OpenCV are imported inside the functions that need them, so the worker starts
fast and still starts when one of them is missing.
"""

from adapters.onnx_runtime.common import feature_available

__all__ = ["describe", "feature_available", "list_cameras", "run", "stream_camera"]


def describe(path: str, provider: str = "") -> dict:
    from adapters.onnx_runtime import signature

    return signature.describe(path, provider)


def run(path: str, mode: str, options_json, image: bytes = b"", provider: str = "") -> dict:
    from adapters.onnx_runtime import runner

    return runner.run(path, mode, options_json, image, provider)


def list_cameras(backend=None) -> tuple[list[dict], str]:
    from adapters.onnx_runtime import camera

    return camera.list_cameras(backend)


def stream_camera(*args, **kwargs):
    from adapters.onnx_runtime import camera

    return camera.stream(*args, **kwargs)
