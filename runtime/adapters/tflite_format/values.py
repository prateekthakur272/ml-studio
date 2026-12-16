"""Values of constant tensors, read lazily from the memory-mapped file."""

import math

import numpy as np

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.tflite_format.flat import Tensor, corrupt

_NUMPY = {
    "float32": "<f4",
    "float16": "<f2",
    "float64": "<f8",
    "int8": "<i1",
    "int16": "<i2",
    "int32": "<i4",
    "int64": "<i8",
    "uint8": "<u1",
    "uint16": "<u2",
    "uint32": "<u4",
    "uint64": "<u8",
    "bool": "u1",
    "bfloat16": "<u2",
}
_QUANTISABLE = {"int8", "uint8", "int16", "uint16", "int32"}


def check_readable(tensor: Tensor) -> None:
    if not tensor.constant:
        raise AdapterError("INVALID_REQUEST", "this tensor has no stored values")
    if tensor.sparse:
        raise AdapterError("INVALID_REQUEST", "Values of sparse tensors are not supported.")
    if tensor.dtype not in _NUMPY:
        raise AdapterError("INVALID_REQUEST", f"values for {tensor.dtype} are not supported")
    if tensor.data_length < tensor.numel * tensor.itemsize:
        raise corrupt("a tensor's data is shorter than its shape")


def is_dequantised(tensor: Tensor) -> bool:
    return tensor.quantization is not None and tensor.dtype in _QUANTISABLE


def _convert(raw: np.ndarray, tensor: Tensor) -> np.ndarray:
    if tensor.dtype == "bool":
        return raw != 0
    if tensor.dtype == "bfloat16":
        return (raw.astype(np.uint32) << 16).view(np.float32)
    return raw


def dequantize(raw: np.ndarray, indices: np.ndarray, tensor: Tensor) -> np.ndarray:
    """`raw` values at flat positions `indices`, as real numbers."""
    q = tensor.quantization
    if q.axis is None:
        scale, zero = q.scale[0], q.zero_point[0]
    else:
        if not 0 <= q.axis < len(tensor.shape) or tensor.shape[q.axis] != len(q.scale):
            raise corrupt("a tensor's quantization does not match its shape")
        inner = math.prod(tensor.shape[q.axis + 1 :])
        along = (indices // inner) % tensor.shape[q.axis]
        scale = np.asarray(q.scale, dtype=np.float64)[along]
        zero = np.asarray(q.zero_point, dtype=np.int64)[along]
    return ((raw.astype(np.int64) - zero) * scale).astype(np.float32)


def read(data, tensor: Tensor, indices: np.ndarray) -> np.ndarray:
    """The elements at flat row-major `indices` (1-D) of a constant tensor."""
    view = np.frombuffer(
        data, dtype=_NUMPY[tensor.dtype], count=tensor.numel, offset=tensor.data_offset
    )
    raw = view[indices]  # a copy: nothing keeps the map alive
    del view
    if is_dequantised(tensor):
        return dequantize(raw, indices, tensor)
    return _convert(raw, tensor)


def slice_indices(shape: tuple, starts: list[int], lengths: list[int]) -> np.ndarray:
    """Flat row-major positions of a validated slice."""
    indices = np.zeros(tuple(lengths), dtype=np.int64)
    stride = 1
    for axis in range(len(shape) - 1, -1, -1):
        step = np.arange(starts[axis], starts[axis] + lengths[axis], dtype=np.int64) * stride
        indices += step.reshape([lengths[axis] if a == axis else 1 for a in range(len(shape))])
        stride *= shape[axis]
    return indices.reshape(-1)


def chunks(data, tensor: Tensor):
    def block(first: int, count: int) -> np.ndarray:
        return read(data, tensor, np.arange(first, first + count, dtype=np.int64))

    yield from fs.stream_chunks(block, tensor.numel)
