"""DescribeModel for TFLite, in the playground's signature JSON."""

from importlib import metadata
from pathlib import Path

from adapters.base.tensors import json_value
from adapters.onnx_runtime import roles, signature
from adapters.onnx_runtime.common import SCHEMA_VERSION
from adapters.tflite_format.sessions import CACHE, CPU, InterpreterCache, Loaded

_PACKAGES = {
    "image": ("pillow",),
    "text": ("tokenizers",),
    "camera": ("pillow", "opencv-python-headless|opencv-python|opencv-contrib-python"),
}


def installed(feature: str) -> bool:
    def present(names: str) -> bool:
        for name in names.split("|"):
            try:
                metadata.version(name)
                return True
            except metadata.PackageNotFoundError:
                continue
        return False

    return all(present(group) for group in ("numpy", "ai-edge-litert", *_PACKAGES[feature]))


def image_layout(meta: dict) -> tuple[str, int] | None:
    """`(layout, channels)` of an image-like input. TFLite is normally NHWC, so the
    last dimension is checked first; int8 pixels count as an image too."""
    shape = meta["shape"]
    if meta["dtype"] not in roles.IMAGE_DTYPES | {"int8"} or shape is None or len(shape) != 4:
        return None
    if shape[3] in (1, 3):
        return "NHWC", shape[3]
    if shape[1] in (1, 3):
        return "NCHW", shape[1]
    return None


def image_block(inputs: list[dict]) -> dict | None:
    for meta in inputs:
        found = image_layout(meta)
        if found is None:
            continue
        layout, channels = found
        h_axis, w_axis = (2, 3) if layout == "NCHW" else (1, 2)
        return {
            "input": meta["name"],
            "layout": layout,
            "channels": channels,
            "height": meta["shape"][h_axis],
            "width": meta["shape"][w_axis],
            "dtype": meta["dtype"],
        }
    return None


def _public(meta: dict) -> dict:
    result = {"name": meta["name"], "dtype": meta["dtype"], "shape": meta["shape"]}
    q = meta["quantization"]
    if q is not None and q.axis is None:
        result["quantization"] = {
            "scale": json_value(q.scale[0]),
            "zero_point": q.zero_point[0],
        }
    return result


def describe_loaded(loaded: Loaded, path: str) -> dict:
    file = Path(path)
    folder = file.parent
    inputs = []
    for meta in loaded.inputs:
        public = _public(meta)
        public["role_hint"] = "image" if image_layout(meta) else roles.text_role(meta) or "other"
        inputs.append(public)
    image = image_block(inputs)
    text = signature._text_block(inputs, folder)
    found = signature.find_labels_file(folder)
    warnings = []
    for meta in inputs:
        if meta["dtype"] in ("resource", "variant"):
            warnings.append(f"Input '{meta['name']}' has type {meta['dtype']}, which is not fed.")
    return {
        "schema_version": SCHEMA_VERSION,
        "model": {"name": file.stem, "path": str(file), "size_bytes": file.stat().st_size},
        "inputs": inputs,
        "outputs": [_public(m) for m in loaded.outputs],
        "providers": [CPU],
        "suggested_mode": signature._suggest(inputs, image, text),
        "image": image,
        "text": text,
        "labels": {"path": str(found[0]), "count": len(found[1])} if found else None,
        "capabilities": {
            "image": image is not None and installed("image"),
            "text": text is not None and installed("text"),
            "camera": image is not None and installed("camera"),
            "tensors": True,
        },
        "warnings": warnings,
    }


def describe(path: str, cache: InterpreterCache | None = None) -> dict:
    return describe_loaded((cache or CACHE).get(path), path)
