"""GGUF adapter: metadata, tensor catalog and on-request dequantisation. A
pure-Python reader; the file is never loaded whole and never modified."""

from pathlib import Path
from typing import Any

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import (
    accumulate_stats,
    element_count,
    tensor_record,
    values_to_json,
)
from adapters.gguf_format import parser
from adapters.gguf_format.types import PLAIN

_CACHE = fs.SmallCache()


def _file(path: str) -> parser.GgufFile:
    key = fs.file_key(path)

    def build() -> parser.GgufFile:
        handle, size = fs.open_file(path)
        with handle:
            return parser.parse(handle, size)

    return _CACHE.get(key, build)


def _dtype(tensor: parser.Tensor) -> tuple[str, str]:
    if tensor.ggml is None:
        name = f"ggml_type_{tensor.type_id}"
        return name, name
    return tensor.ggml.dtype, tensor.ggml.source


def _warnings(info: parser.GgufFile) -> list[str]:
    if info.unknown_types:
        return [
            f"{info.unknown_types} tensors use a ggml type this version does not know; "
            "their size and values are not available."
        ]
    return []


def _dequantiser(tensor: parser.Tensor):
    from adapters.gguf_format.dequant import DEQUANTISERS

    dtype = _dtype(tensor)[0]
    function = DEQUANTISERS.get(dtype)
    if function is None:
        raise AdapterError("INVALID_REQUEST", f"values for {dtype} are not supported")
    return function


def _dequantise(handle, tensor: parser.Tensor, function, first: int, count: int):
    """Elements [first, first + count) of a quantised tensor, reading only the
    blocks that cover them."""
    import numpy as np

    block, size = tensor.ggml.block, tensor.ggml.size
    begin = first // block
    end = (first + count + block - 1) // block
    raw = fs.read_exact(handle, tensor.offset + begin * size, (end - begin) * size)
    values = function(np.frombuffer(raw, dtype=np.uint8).reshape(-1, size)).reshape(-1)
    skip = first - begin * block
    return values[skip : skip + count]


class GgufAdapter:
    id = "gguf"
    display_name = "GGUF"
    extensions = (".gguf",)

    @property
    def supports_inference(self) -> bool:
        from adapters import llm

        return llm.available()

    def available(self) -> tuple[bool, str | None]:
        try:
            import numpy  # noqa: F401
        except ImportError:
            return False, "The 'numpy' package is not installed."
        return True, None

    def sniff(self, path: str) -> bool:
        return fs.sniff_bytes(path, 4) == b"GGUF"

    def inspect(self, path: str) -> dict[str, Any]:
        info = _file(path)
        return fs.weights_inspect(
            format_id=self.id,
            name=info.model_name or Path(path).stem,
            size=info.size,
            warnings=_warnings(info),
            partial=bool(info.unknown_types),
        )

    def _header(self, path: str) -> dict[str, Any]:
        """What the playground shows about a model, from its header alone."""
        info = _file(path)
        meta = dict(info.metadata)
        arch = info.architecture
        context = meta.get(f"{arch}.context_length")
        return {
            "architecture": arch,
            "name": info.model_name,
            "context_length": context if type(context) is int else None,
            "layers": meta.get(f"{arch}.block_count"),
            "embedding_size": meta.get(f"{arch}.embedding_length"),
            "has_chat_template": "tokenizer.chat_template" in meta,
            "quantization": meta.get("general.file_type"),
        }

    def describe_model(self, path: str) -> dict[str, Any]:
        from adapters import llm

        return llm.describe(path, self._header(path))

    def run_inference(self, path, mode, options_json, image, provider) -> dict[str, Any]:
        raise AdapterError("INVALID_REQUEST", "Language models are used through chat.")

    def generate(self, path: str, request_json: str, stop):
        from adapters import llm

        yield from llm.generate(path, request_json, self._header(path)["context_length"], stop)

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        info = _file(path)
        tensors = []
        summary: dict[str, int] = {}
        for tensor in info.tensors:
            dtype, source = _dtype(tensor)
            summary[dtype] = summary.get(dtype, 0) + 1
            tensors.append(tensor_record(tensor.name, tensor.shape, dtype, source, tensor.nbytes))
        ir = fs.weights_only_ir(
            name=info.model_name or Path(path).stem,
            source_format=self.id,
            tensors=tensors,
            warnings=_warnings(info),
            partial=bool(info.unknown_types),
            format_details={
                "version": info.version,
                "alignment": info.alignment,
                "architecture": info.architecture,
                "metadata": dict(info.metadata),
                "metadata_count": info.metadata_total,
                "quantization_summary": summary,
            },
        )
        return ir, info.size

    def _find(self, path: str, name: str) -> parser.Tensor:
        tensor = _file(path).index.get(name)
        if tensor is None:
            raise fs.not_found_tensor()
        return tensor

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        tensor = self._find(path, name)
        dtype = _dtype(tensor)[0]
        handle, _ = fs.open_file(path)
        with handle:
            if tensor.ggml is not None and dtype in PLAIN:
                return fs.region_slice(handle, tensor.offset, tensor.shape, dtype, starts, lengths)
            function = _dequantiser(tensor)
            starts, lengths = fs.slice_bounds(tensor.shape, starts, lengths)
            import numpy as np

            parts = [
                _dequantise(handle, tensor, function, first, count)
                for first, count in fs.element_runs(tensor.shape, starts, lengths)
            ]
        values = np.concatenate(parts) if parts else np.zeros(0, dtype=np.float32)
        return {
            "dtype": "float32",
            "shape": lengths,
            "values": values_to_json(values),
            "exact": False,
            "note": f"Dequantised from {dtype}; values are approximations of the original weights.",
        }

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict[str, Any]:
        tensor = self._find(path, name)
        dtype = _dtype(tensor)[0]
        handle, _ = fs.open_file(path)
        with handle:
            if tensor.ggml is not None and dtype in PLAIN:
                return fs.region_stats(
                    handle, tensor.offset, tensor.shape, dtype, is_active=is_active
                )
            function = _dequantiser(tensor)
            numel = element_count(tensor.shape)

            def read(first: int, count: int):
                return _dequantise(handle, tensor, function, first, count)

            return accumulate_stats(fs.stream_chunks(read, numel), numel, is_active=is_active)


ADAPTER = GgufAdapter()
