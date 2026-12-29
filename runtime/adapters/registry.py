"""The format registry: which adapter reads a file (docs/architecture/formats.md).

Adapter packages are imported on first use, so the worker starts without them
and keeps working when one is missing or broken. Detection never trusts the
extension alone.
"""

import importlib
import threading
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from services.log import log

# Format id -> module exposing ADAPTER. The order is the order in which every
# adapter sniffs an unrecognised file.
MODULES: dict[str, str] = {
    "safetensors": "adapters.safetensors_format",
    "pytorch": "adapters.pytorch_format",
    "tflite": "adapters.tflite_format",
    "gguf": "adapters.gguf_format",
    "numpy": "adapters.numpy_format",
    "keras": "adapters.keras_format",
    "onnx": "adapters.onnx_format",
}
# Which adapter to try first for an extension, so detection imports only that one.
_EXTENSIONS = {
    ".onnx": "onnx",
    ".safetensors": "safetensors",
    ".pt": "pytorch",
    ".pth": "pytorch",
    ".bin": "pytorch",
    ".tflite": "tflite",
    ".gguf": "gguf",
    ".npy": "numpy",
    ".npz": "numpy",
    ".h5": "keras",
    ".hdf5": "keras",
    ".keras": "keras",
}
_SUPPORTED_TEXT = "ONNX, SafeTensors, PyTorch, TensorFlow Lite, GGUF, Keras/HDF5 and NumPy"

_PICKLE = (
    "Pickle files run code when they are loaded (executable serialisation), so they are "
    "not opened directly. They can be loaded inside a sandbox, after you confirm, and "
    "kept as SafeTensors."
)
_KERAS = "HDF5 support is not installed in the worker."
_COREML = "Core ML models are not supported."
_OPENVINO = "OpenVINO models (.xml/.bin) are not supported."
_TENSORRT = "TensorRT engines are not supported."
_SAVEDMODEL = (
    "TensorFlow SavedModel folders are not supported. Convert the model to TensorFlow Lite or ONNX."
)
_REFUSED = {
    ".pkl": _PICKLE,
    ".pickle": _PICKLE,
    ".joblib": _PICKLE,
    ".mlmodel": _COREML,
    ".mlpackage": _COREML,
    ".engine": _TENSORRT,
    ".plan": _TENSORRT,
    ".xml": _OPENVINO,
}

_lock = threading.RLock()
_loaded: dict[str, Any] = {}  # format id -> adapter, or None when it failed to import


@dataclass(frozen=True)
class Detection:
    adapter: Any
    note: str | None = None


def _refusal(extension: str) -> AdapterError:
    """Pickles can be loaded in a sandbox, with consent; the rest cannot be read."""
    message = _REFUSED[extension]
    code = "UNSAFE_FORMAT_REQUIRES_CONSENT" if message is _PICKLE else "UNSUPPORTED_FORMAT"
    return AdapterError(code, message)


def reset() -> None:
    """Forgets imported adapters (for tests)."""
    with _lock:
        _loaded.clear()


def _load(format_id: str):
    with _lock:
        if format_id not in _loaded:
            try:
                _loaded[format_id] = importlib.import_module(MODULES[format_id]).ADAPTER
            except Exception as error:  # a broken adapter must never break the others
                _loaded[format_id] = None
                log(
                    "warning",
                    "DEPENDENCY_MISSING",
                    f"format {format_id} is unavailable: {type(error).__name__}",
                )
        return _loaded[format_id]


def _availability(adapter) -> tuple[bool, str | None]:
    try:
        return adapter.available()
    except Exception as error:
        return False, f"the dependency check failed ({type(error).__name__})"


def adapter_for(format_id: str):
    if format_id not in MODULES:
        raise AdapterError("UNSUPPORTED_FORMAT", "This format is not supported.")
    adapter = _load(format_id)
    if adapter is None:
        raise AdapterError(
            "DEPENDENCY_MISSING", f"Support for {format_id} files is not installed in the worker."
        )
    return adapter


def available_formats() -> list[str]:
    found = []
    for format_id in MODULES:
        adapter = _load(format_id)
        if adapter is not None and _availability(adapter)[0]:
            found.append(format_id)
    return sorted(found)


def unavailable_formats() -> list[str]:
    """Adapters that imported but cannot run here (a package is missing)."""
    found = []
    for format_id in MODULES:
        adapter = _load(format_id)
        if adapter is None:
            continue
        ok, reason = _availability(adapter)
        if not ok:
            log("info", "DEPENDENCY_MISSING", f"format {format_id} is unavailable: {reason}")
            found.append(format_id)
    return sorted(found)


def _sniffs(adapter, path: str) -> bool:
    try:
        return bool(adapter.sniff(path))
    except Exception as error:
        log("warning", "INTERNAL_ERROR", f"sniffing as {adapter.id} raised {type(error).__name__}")
        return False


def _ready(detection: Detection) -> Detection:
    ok, reason = _availability(detection.adapter)
    if not ok:
        raise AdapterError("DEPENDENCY_MISSING", reason or "A required package is missing.")
    return detection


def resolve(path: str) -> Detection:
    """The adapter for a file, with a note when the extension misled."""
    file = Path(path)
    if not file.is_absolute() or not file.exists():
        raise fs.not_found()
    extension = file.suffix.lower()
    if file.is_dir():
        if (file / "saved_model.pb").is_file() or (file / "saved_model.pbtxt").is_file():
            raise AdapterError("UNSUPPORTED_FORMAT", _SAVEDMODEL)
        if extension in _REFUSED:
            raise _refusal(extension)
        raise AdapterError("UNSUPPORTED_FORMAT", "Choose a model file, not a folder.")
    if not file.is_file():
        raise fs.not_found()
    if extension in _REFUSED:
        raise _refusal(extension)

    claimed = _EXTENSIONS.get(extension)
    if claimed is not None:
        adapter = _load(claimed)
        if adapter is not None and _sniffs(adapter, path):
            return _ready(Detection(adapter))

    for format_id in MODULES:
        if format_id == claimed:
            continue
        adapter = _load(format_id)
        if adapter is None or not _sniffs(adapter, path):
            continue
        note = None
        if extension not in adapter.extensions:
            note = (
                f"The file extension does not match its content; it was read as "
                f"{adapter.display_name}."
            )
        return _ready(Detection(adapter, note))

    return _unrecognised(file, extension, claimed)


def _unrecognised(file: Path, extension: str, claimed: str | None) -> Detection:
    """A file no adapter recognises. With a known extension that format's
    adapter explains what is wrong (truncated, legacy layout...); otherwise the
    refusal names what the file looks like."""
    if extension == ".bin" and file.with_suffix(".xml").is_file():
        raise AdapterError("UNSUPPORTED_FORMAT", _OPENVINO)
    if file.name in ("saved_model.pb", "saved_model.pbtxt"):
        raise AdapterError("UNSUPPORTED_FORMAT", _SAVEDMODEL)
    if claimed is not None:
        return _ready(Detection(adapter_for(claimed)))
    head = fs.sniff_bytes(str(file), 16)
    if head.startswith(b"\x89HDF\r\n\x1a\n"):
        raise AdapterError("UNSUPPORTED_FORMAT", _KERAS)
    if len(head) > 1 and head[0] == 0x80 and 2 <= head[1] <= 5:
        raise AdapterError("UNSAFE_FORMAT_REQUIRES_CONSENT", _PICKLE)
    raise AdapterError(
        "UNSUPPORTED_FORMAT",
        f"This file is not a recognised model format. Supported: {_SUPPORTED_TEXT}.",
    )


def detect(path: str):
    return resolve(path).adapter


def runner_for(path: str):
    """The adapter of a file that can be run, or UNSUPPORTED_FORMAT."""
    adapter = detect(path)
    if not getattr(adapter, "supports_inference", False):
        raise AdapterError(
            "UNSUPPORTED_FORMAT",
            f"{adapter.display_name} files cannot be run here yet; "
            "open the Tensors tab to inspect the weights.",
        )
    return adapter
