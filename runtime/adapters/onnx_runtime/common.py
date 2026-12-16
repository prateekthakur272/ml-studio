"""Shared limits, dtype names, JSON option parsing and error helpers."""

import json
import math

from adapters.base.errors import AdapterError

SCHEMA_VERSION = "1.0"

# Limits from docs/architecture/playground.md.
MAX_IMAGE_BYTES = 25 * 1024 * 1024
MAX_IMAGE_PIXELS = 64_000_000
MAX_TEXT_BYTES = 1024 * 1024
MAX_TOKEN_IDS = 100_000
MAX_TENSOR_BYTES = 256 * 1024 * 1024
MAX_INLINE_VALUES = 1_000_000
MAX_FIRST_VALUES = 32
STATS_LIMIT = 16_000_000
MAX_FPS = 30.0
DEFAULT_FPS = 10.0
SESSION_CACHE_SIZE = 2
PREVIEW_SIDE = 640
PREVIEW_QUALITY = 70
MAX_OPTIONS_BYTES = 32 * 1024 * 1024
MAX_SIDE = 16384
MAX_TOP_K = 1000
DEFAULT_TOP_K = 5

_ORT_TYPES = {
    "tensor(float)": "float32",
    "tensor(float16)": "float16",
    "tensor(double)": "float64",
    "tensor(bfloat16)": "bfloat16",
    "tensor(int8)": "int8",
    "tensor(int16)": "int16",
    "tensor(int32)": "int32",
    "tensor(int64)": "int64",
    "tensor(uint8)": "uint8",
    "tensor(uint16)": "uint16",
    "tensor(uint32)": "uint32",
    "tensor(uint64)": "uint64",
    "tensor(bool)": "bool",
    "tensor(string)": "string",
}
INTEGER_DTYPES = frozenset(
    {"int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64"}
)
FLOAT_DTYPES = frozenset({"float16", "float32", "float64"})
NUMPY_DTYPES = {name: name for name in (INTEGER_DTYPES | FLOAT_DTYPES | {"bool"})}


def invalid(message: str) -> AdapterError:
    return AdapterError("INVALID_REQUEST", message)


def dtype_name(ort_type: str) -> str:
    """Canonical dtype for an ONNX Runtime type string such as `tensor(float)`."""
    if ort_type in _ORT_TYPES:
        return _ORT_TYPES[ort_type]
    if ort_type.startswith("seq("):
        return "sequence"
    if ort_type.startswith("map("):
        return "map"
    return ort_type


def clean_dim(dim):
    """Shape entries are an int (fixed), a string (symbolic) or None (unknown)."""
    if isinstance(dim, bool):
        return None
    if isinstance(dim, int):
        return dim if dim >= 0 else None
    if isinstance(dim, str) and dim:
        return dim
    return None


def tensor_meta(node_arg) -> dict:
    """A model input/output as `{name, dtype, shape}`."""
    shape = node_arg.shape
    return {
        "name": node_arg.name,
        "dtype": dtype_name(node_arg.type),
        "shape": None if shape is None else [clean_dim(d) for d in shape],
    }


def parse_options(raw) -> dict:
    """Parses `options_json` (bytes or str). Empty means no options."""
    if raw is None or len(raw) == 0:
        return {}
    if len(raw) > MAX_OPTIONS_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The options are too large.")
    try:
        value = json.loads(raw)
    except (ValueError, RecursionError) as error:
        raise invalid("The options are not valid JSON.") from error
    if not isinstance(value, dict):
        raise invalid("The options must be a JSON object.")
    return value


def as_int(value, name: str, low: int, high: int) -> int:
    if isinstance(value, bool) or not isinstance(value, int | float) or value != int(value):
        raise invalid(f"'{name}' must be an integer.")
    number = int(value)
    if not low <= number <= high:
        raise invalid(f"'{name}' must be between {low} and {high}.")
    return number


def top_k_option(options: dict) -> int:
    if options.get("top_k") is None:
        return DEFAULT_TOP_K
    return as_int(options["top_k"], "top_k", 1, MAX_TOP_K)


def finite_number(value, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, int | float) or not math.isfinite(value):
        raise invalid(f"'{name}' must be a finite number.")
    return float(value)


def ms(seconds: float) -> float:
    return round(seconds * 1000.0, 3)


_PACKAGES = {
    "run": (("onnxruntime", "onnxruntime-silicon", "onnxruntime-gpu"), ("numpy",), ("onnx",)),
    "image": (("pillow", "Pillow"),),
    "text": (("tokenizers",),),
    "camera": (
        ("opencv-python-headless", "opencv-python", "opencv-contrib-python"),
        ("pillow", "Pillow"),
    ),
}


def feature_available(feature: str) -> bool:
    """Whether the packages for `run`, `image`, `text` or `camera` are installed.

    Read from package metadata, so nothing heavy is imported.
    """
    from importlib import metadata

    def installed(names: tuple[str, ...]) -> bool:
        for name in names:
            try:
                metadata.version(name)
                return True
            except metadata.PackageNotFoundError:
                continue
        return False

    groups = _PACKAGES[feature]
    if feature != "run":
        groups = _PACKAGES["run"] + groups
    return all(installed(group) for group in groups)
