"""TensorFlow Lite models: the operator graph, constant tensors and, through
LiteRT, running them. See docs/architecture/formats.md.

Nothing heavy is imported here; numpy and ai-edge-litert are imported by the
modules the methods load on first use.
"""

from importlib.util import find_spec
from pathlib import Path

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import accumulate_stats, normalize_slice, values_to_json

__all__ = ["ADAPTER", "TFLiteAdapter"]

IR_SCHEMA_VERSION = "1.1"
_MODELS = fs.SmallCache(capacity=2)


def _model(path: str):
    from adapters.tflite_format import flat

    if not Path(path).is_file():
        raise fs.not_found()
    return _MODELS.get(fs.file_key(path), lambda: flat.read_model(path))


def _tensor(path: str, name: str):
    from adapters.tflite_format import graph, values

    model = _model(path)
    for names, subgraph in zip(graph.tensor_names(model), model.graphs, strict=True):
        if name in names:
            tensor = subgraph.tensors[names.index(name)]
            values.check_readable(tensor)
            return tensor
    raise fs.not_found_tensor()


def _note(tensor) -> str:
    q = tensor.quantization
    if q.axis is None:
        how = f"scale {q.scale[0]:.6g}, zero point {q.zero_point[0]}"
    else:
        how = f"a scale per slice of dimension {q.axis}"
    return f"Dequantised from {tensor.dtype} ({how}); values are approximations."


class TFLiteAdapter:
    id = "tflite"
    display_name = "TensorFlow Lite"
    extensions = (".tflite",)
    supports_inference = True

    def available(self) -> tuple[bool, str | None]:
        if find_spec("numpy") is None:
            return False, "numpy is not installed in the worker."
        if find_spec("ai_edge_litert") is None:
            return False, "LiteRT (ai-edge-litert) is not installed in the worker."
        return True, None

    def sniff(self, path: str) -> bool:
        return fs.sniff_bytes(path, 8)[4:8] == b"TFL3"

    def convert(self, path: str) -> tuple[dict, int]:
        from adapters.tflite_format import graph

        model = _model(path)
        file = Path(path)
        graphs, warnings, _ = graph.build(model)
        ir = {
            "schema_version": IR_SCHEMA_VERSION,
            "model": {
                "name": file.stem,
                "source_format": "tflite",
                "framework": "TensorFlow Lite",
                "framework_version": None,
                "ir_version": model.version,
                "doc_string": model.description[:4000],
                "opsets": {},
                "support_level": "partial" if warnings else "full",
                "warnings": warnings,
                "format_details": graph.format_details(model),
                "graphs": graphs,
            },
        }
        return ir, file.stat().st_size

    def inspect(self, path: str) -> dict:
        ir, size = self.convert(path)
        model = ir["model"]
        return {
            "format": "tflite",
            "artifact_kind": "complete",
            "model_name": model["name"],
            "framework": model["framework"],
            "framework_version": "",
            "support_level": model["support_level"],
            "warnings": model["warnings"],
            "size_bytes": size,
            "node_count": sum(len(g["nodes"]) for g in model["graphs"]),
        }

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict:
        tensor = _tensor(path, name)
        starts, lengths = normalize_slice(list(tensor.shape), list(starts), list(lengths))
        from adapters.tflite_format import flat, values

        indices = values.slice_indices(tensor.shape, starts, lengths)
        with flat.mapped(path) as data:
            block = values.read(data, tensor, indices)
        converted = values.is_dequantised(tensor)
        return {
            "dtype": "float32" if converted else tensor.dtype,
            "shape": lengths,
            "values": values_to_json(block),
            "exact": not converted,
            "note": _note(tensor) if converted else "",
        }

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict:
        tensor = _tensor(path, name)
        from adapters.tflite_format import flat, values

        with flat.mapped(path) as data:
            return accumulate_stats(values.chunks(data, tensor), tensor.numel, is_active=is_active)

    # -- playground ----------------------------------------------------------

    def describe_model(self, path: str) -> dict:
        from adapters.tflite_format import signature

        self._require()
        return signature.describe(path)

    def run_inference(self, path: str, mode: str, options, image: bytes, provider: str) -> dict:
        from adapters.tflite_format import runner

        self._require()
        return runner.run(path, mode, options, image, provider)

    def stream_camera(
        self, path, camera_index, options, provider, max_fps, is_active, backend=None
    ):
        from adapters.tflite_format import camera

        self._require()
        return camera.stream(path, camera_index, options, provider, max_fps, is_active, backend)

    def _require(self) -> None:
        ok, reason = self.available()
        if not ok:
            raise AdapterError("DEPENDENCY_MISSING", reason)


ADAPTER = TFLiteAdapter()
