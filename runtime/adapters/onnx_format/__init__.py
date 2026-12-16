"""ONNX as a format adapter: a thin wrapper over `adapters.onnx_adapter`
(inspection and graph) and `adapters.onnx_runtime` (playground), plus bounded
access to initializer values."""

from importlib import metadata
from pathlib import Path
from typing import Any

from adapters import format_support as fs
from adapters import onnx_adapter, onnx_runtime
from adapters.base.errors import AdapterError
from adapters.base.tensors import (
    accumulate_stats,
    element_count,
    values_to_json,
)

# Parsed models up to this size are kept (one at a time) between slice requests.
CACHE_LIMIT_BYTES = 128 * 1024 * 1024
_CACHE = fs.SmallCache(capacity=1)
_OTHER_MAGIC = (b"GGUF", b"\x93NUMPY", b"PK\x03\x04", b"\x89HDF", b"\x80\x02", b"\x80\x04")


def _model(path: str):
    key = fs.file_key(path)
    if key[2] > CACHE_LIMIT_BYTES:
        return onnx_adapter._load(path)[0]
    return _CACHE.get(key, lambda: onnx_adapter._load(path)[0])


def _find_initializer(graph, name: str, depth: int = 0):
    """(tensor proto, is_sparse) of an initializer, searching subgraphs too."""
    for tensor in graph.initializer:
        if tensor.name == name:
            return tensor, False
    for sparse in graph.sparse_initializer:
        if sparse.values.name == name:
            return sparse.values, True
    if depth < onnx_adapter.MAX_SUBGRAPH_DEPTH:
        for node in graph.node:
            for attribute in node.attribute:
                subgraphs = list(attribute.graphs)
                if attribute.HasField("g"):
                    subgraphs.append(attribute.g)
                for subgraph in subgraphs:
                    found = _find_initializer(subgraph, name, depth + 1)
                    if found is not None:
                        return found
    return None


def _initializer(path: str, name: str):
    """(numpy array, canonical dtype) of one initializer."""
    found = _find_initializer(_model(path).graph, name)
    if found is None:
        raise fs.not_found_tensor()
    proto, sparse = found
    from onnx import TensorProto, numpy_helper

    if sparse:
        raise AdapterError("INVALID_REQUEST", "Values of sparse tensors are not supported.")
    if proto.data_location == TensorProto.EXTERNAL or proto.external_data:
        raise AdapterError(
            "INVALID_REQUEST",
            "This tensor is stored in an external data file, so its values are not available.",
        )
    dtype = onnx_adapter._type_name(proto.data_type)[0]
    if proto.data_type in (TensorProto.STRING, TensorProto.UNDEFINED):
        raise AdapterError("INVALID_REQUEST", f"values for {dtype} are not supported")
    try:
        array = numpy_helper.to_array(proto)
    except MemoryError:
        raise
    except Exception as error:
        raise AdapterError(
            "ARTIFACT_CORRUPT", "The tensor data does not match its shape."
        ) from error
    return array, dtype


def _numeric(array, dtype: str):
    """ml_dtypes types (bfloat16, float8, int4, ...) as ordinary numpy types;
    every value is representable."""
    import numpy as np

    if array.dtype.kind in "fiub":
        return array
    if "float" in dtype:
        return array.astype(np.float32)
    return array.astype(np.uint8 if dtype.startswith("uint") else np.int8)


class OnnxFormatAdapter:
    id = "onnx"
    display_name = "ONNX"
    extensions = (".onnx",)
    supports_inference = True

    def available(self) -> tuple[bool, str | None]:
        try:
            metadata.version("onnx")
        except metadata.PackageNotFoundError:
            return False, "The 'onnx' package is not installed."
        return True, None

    def sniff(self, path: str) -> bool:
        # ONNX has no magic number: the extension, unless the content is
        # plainly something else. The parse in inspect/convert is the proof.
        if Path(path).suffix.lower() != ".onnx":
            return False
        head = fs.sniff_bytes(path, 16)
        return not (head.startswith(_OTHER_MAGIC) or head[4:8] == b"TFL3" or head[8:9] == b"{")

    def inspect(self, path: str) -> dict[str, Any]:
        return onnx_adapter.inspect(path)

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        return onnx_adapter.convert(path)

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        array, dtype = _initializer(path, name)
        shape = list(array.shape)
        starts, lengths = fs.slice_bounds(shape, starts, lengths)
        window = tuple(slice(s, s + n) for s, n in zip(starts, lengths, strict=True))
        block = _numeric(array[window], dtype)
        return {
            "dtype": dtype,
            "shape": lengths,
            "values": values_to_json(block),
            "exact": True,
            "note": "",
        }

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict[str, Any]:
        array, dtype = _initializer(path, name)
        numel = element_count(list(array.shape))
        flat = array.reshape(-1)

        def read(first: int, count: int):
            return _numeric(flat[first : first + count], dtype)

        return accumulate_stats(fs.stream_chunks(read, numel), numel, is_active=is_active)

    # -- playground ----------------------------------------------------------

    def describe_model(self, path: str) -> dict[str, Any]:
        return onnx_runtime.describe(path)

    def run_inference(self, path: str, mode: str, options, image: bytes, provider: str):
        return onnx_runtime.run(path, mode, options, image, provider)

    def stream_camera(
        self, path, camera_index, options, provider, max_fps, is_active, backend=None
    ):
        return onnx_runtime.stream_camera(
            path, camera_index, options, provider, max_fps, is_active, backend
        )


ADAPTER = OnnxFormatAdapter()
