"""Heuristics that guess what a model input is for, from names, dtypes and shapes."""

from adapters.onnx_runtime.common import FLOAT_DTYPES, INTEGER_DTYPES

_ID_NAMES = ("input_ids", "input_id", "token_ids", "ids", "tokens", "input_tokens")
_MASK_NAMES = ("attention_mask", "input_mask", "mask", "padding_mask")
_TYPE_NAMES = ("token_type_ids", "segment_ids", "token_type_id")
IMAGE_DTYPES = FLOAT_DTYPES | {"uint8"}


def image_layout(meta: dict) -> tuple[str, int] | None:
    """`(layout, channels)` when the input looks like an image, else None."""
    shape = meta["shape"]
    if meta["dtype"] not in IMAGE_DTYPES or shape is None or len(shape) != 4:
        return None
    if shape[1] in (1, 3) and isinstance(shape[1], int):
        return "NCHW", shape[1]
    if shape[3] in (1, 3) and isinstance(shape[3], int):
        return "NHWC", shape[3]
    return None


def text_role(meta: dict) -> str | None:
    """`text_ids`, `attention_mask` or `token_type_ids` for [batch, sequence] integer inputs."""
    shape = meta["shape"]
    if meta["dtype"] not in INTEGER_DTYPES | {"bool"} or shape is None or len(shape) != 2:
        return None
    name = meta["name"].lower()
    if name in _TYPE_NAMES or "token_type" in name:
        return "token_type_ids"
    if name in _MASK_NAMES or name.endswith("attention_mask"):
        return "attention_mask"
    if name in _ID_NAMES or name.endswith("input_ids"):
        return "text_ids"
    return None


def role_hint(meta: dict) -> str:
    if image_layout(meta) is not None:
        return "image"
    return text_role(meta) or "other"
