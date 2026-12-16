"""Tensor values, read lazily from a storage: only the bytes that are asked for."""

import math

import numpy as np

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.pytorch_format.archive import Archive, Storage, corrupt
from adapters.pytorch_format.pickle_reader import TensorRef

NEAR_SPAN_BYTES = 4 * 1024 * 1024  # below this a slice is read in one piece
RUN_GAP_BYTES = 64 * 1024
RUN_BYTES = 4 * 1024 * 1024
STATS_SPAN_BYTES = 128 * 1024 * 1024  # widest region read for one chunk of a sparse view
SPARSE_CHUNK = 1 << 20


def check_readable(tensor: TensorRef) -> None:
    if tensor.dtype.numpy is None and tensor.dtype.canonical != "bfloat16":
        raise AdapterError(
            "INVALID_REQUEST", f"Values for {tensor.dtype.canonical} tensors are not supported."
        )


def open_storage(archive: Archive, tensor: TensorRef) -> Storage:
    storage = archive.open_storage(tensor.storage.key)
    if not tensor.in_bounds or (tensor.max_index + 1) * tensor.dtype.itemsize > storage.size:
        raise corrupt("a tensor extends past its storage")
    return storage


def decode(raw: bytes, tensor: TensorRef, byte_order: str) -> np.ndarray:
    order = "<" if byte_order == "little" else ">"
    name = tensor.dtype.canonical
    if name == "bfloat16":
        bits = np.frombuffer(raw, dtype=order + "u2").astype(np.uint32) << 16
        return bits.view(np.float32)
    if name == "bool":
        return np.frombuffer(raw, dtype=np.uint8) != 0
    return np.frombuffer(raw, dtype=np.dtype(tensor.dtype.numpy).newbyteorder(order))


def _result_dtype(tensor: TensorRef) -> np.dtype:
    if tensor.dtype.canonical == "bfloat16":
        return np.dtype(np.float32)
    return np.dtype(tensor.dtype.numpy)


def gather(storage: Storage, tensor: TensorRef, indices: np.ndarray, byte_order: str):
    """The storage elements at `indices` (any shape), reading as little as practical."""
    flat = indices.reshape(-1)
    result = np.empty(flat.size, dtype=_result_dtype(tensor))
    if flat.size:
        size = tensor.dtype.itemsize
        low, high = int(flat.min()), int(flat.max())
        if (high - low + 1) * size <= NEAR_SPAN_BYTES:
            block = decode(storage.read(low * size, (high - low + 1) * size), tensor, byte_order)
            result[:] = block[flat - low]
        else:
            order = np.argsort(flat, kind="stable")
            ordered = flat[order]
            gaps = np.flatnonzero(np.diff(ordered) * size > RUN_GAP_BYTES) + 1
            for run in np.split(np.arange(ordered.size), gaps):
                first = 0
                while first < run.size:
                    start = int(ordered[run[first]])
                    limit = start + RUN_BYTES // size
                    last = int(np.searchsorted(ordered[run], limit))
                    part = run[first:last]
                    count = int(ordered[part[-1]]) - start + 1
                    block = decode(storage.read(start * size, count * size), tensor, byte_order)
                    result[order[part]] = block[ordered[part] - start]
                    first = last
    return result.reshape(indices.shape)


def slice_indices(tensor: TensorRef, starts: list[int], lengths: list[int]) -> np.ndarray:
    indices = np.full(tuple(lengths), tensor.offset, dtype=np.int64)
    rank = len(lengths)
    for axis, (start, length, stride) in enumerate(
        zip(starts, lengths, tensor.stride, strict=True)
    ):
        step = np.arange(start, start + length, dtype=np.int64) * stride
        indices += step.reshape([length if a == axis else 1 for a in range(rank)])
    return indices


def read_slice(
    archive: Archive, tensor: TensorRef, starts: list[int], lengths: list[int]
) -> np.ndarray:
    """`starts` and `lengths` must already be validated against the shape."""
    check_readable(tensor)
    if math.prod(lengths) == 0:
        return np.empty(tuple(lengths), dtype=_result_dtype(tensor))
    storage = open_storage(archive, tensor)
    return gather(storage, tensor, slice_indices(tensor, starts, lengths), archive.byte_order)


def is_dense(tensor: TensorRef) -> bool:
    """True when the elements fill one contiguous block, in any dimension order."""
    expected = 1
    pairs = sorted((s, d) for d, s in zip(tensor.shape, tensor.stride, strict=True) if d != 1)
    for stride, dim in pairs:
        if stride != expected:
            return False
        expected *= dim
    return True


def stats_chunks(archive: Archive, tensor: TensorRef):
    """1-D arrays covering the tensor (or a spread sample of it), one at a time."""
    check_readable(tensor)
    if tensor.numel == 0:
        return
    storage = open_storage(archive, tensor)
    size = tensor.dtype.itemsize

    def read_block(first: int, count: int) -> np.ndarray:
        raw = storage.read(first * size, count * size)
        return decode(raw, tensor, archive.byte_order)

    def read_dense(first: int, count: int) -> np.ndarray:
        return read_block(tensor.offset + first, count)

    def read_sparse(first: int, count: int) -> np.ndarray:
        positions = np.unravel_index(np.arange(first, first + count), tensor.shape)
        indices = np.full(count, tensor.offset, dtype=np.int64)
        for axis, stride in zip(positions, tensor.stride, strict=True):
            indices += axis.astype(np.int64) * stride
        low, high = int(indices.min()), int(indices.max())
        if (high - low + 1) * size > STATS_SPAN_BYTES:
            raise AdapterError(
                "RESOURCE_EXHAUSTED", "This view is too widely spaced to compute statistics."
            )
        return read_block(low, high - low + 1)[indices - low]

    if is_dense(tensor):
        yield from fs.stream_chunks(read_dense, tensor.numel)
    else:
        yield from fs.stream_chunks(read_sparse, tensor.numel, chunk=SPARSE_CHUNK)
