"""ONNX Runtime sessions: safety checks, provider fallback and a small LRU cache.

Sessions use default options only. Custom-op libraries are never registered and
no profiling output is enabled.
"""

import os
import threading
from collections import OrderedDict
from dataclasses import dataclass, field
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.onnx_runtime.common import SESSION_CACHE_SIZE, tensor_meta

CPU = "CPUExecutionProvider"
_SHORT_NAMES = {
    "cpu": CPU,
    "coreml": "CoreMLExecutionProvider",
    "cuda": "CUDAExecutionProvider",
    "directml": "DmlExecutionProvider",
    "dml": "DmlExecutionProvider",
}
OUTSIDE_FOLDER = "This model refers to files outside its folder."


@dataclass
class Loaded:
    """A session with the provider it really uses and any notes about that."""

    session: object
    provider: str
    notes: list[str] = field(default_factory=list)
    # Names of inputs/outputs the model declares without any shape (unknown rank).
    shapeless: frozenset = frozenset()

    def inputs(self) -> list[dict]:
        return [self._meta(i) for i in self.session.get_inputs()]

    def outputs(self) -> list[dict]:
        return [self._meta(o) for o in self.session.get_outputs()]

    def _meta(self, node_arg) -> dict:
        meta = tensor_meta(node_arg)
        if node_arg.name in self.shapeless:
            meta["shape"] = None  # ONNX Runtime reports [] for both scalars and unknown rank
        return meta


def resolve_model(path: str) -> Path:
    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")
    if file.suffix.lower() != ".onnx":
        raise AdapterError("UNSUPPORTED_FORMAT", "Only .onnx files can be imported.")
    return file


def _tensors(graph):
    """Every tensor proto in a graph, including subgraphs."""
    yield from graph.initializer
    for node in graph.node:
        for attribute in node.attribute:
            if attribute.HasField("t"):
                yield attribute.t
            yield from attribute.tensors
            if attribute.HasField("g"):
                yield from _tensors(attribute.g)
            for sub in attribute.graphs:
                yield from _tensors(sub)


def scan_model(path: Path) -> tuple[list[str], frozenset]:
    """External-data locations and shapeless value names, without reading any data."""
    import onnx

    try:
        model = onnx.load_model(path, format="protobuf", load_external_data=False)
    except MemoryError as error:
        raise AdapterError("RESOURCE_EXHAUSTED", "Not enough memory to read the model.") from error
    except Exception as error:
        raise AdapterError("ARTIFACT_CORRUPT", "The file is not a readable ONNX model.") from error
    found = []
    for tensor in _tensors(model.graph):
        if tensor.data_location == 1:  # EXTERNAL
            found.append(next((e.value for e in tensor.external_data if e.key == "location"), ""))
    shapeless = frozenset(
        v.name
        for v in (*model.graph.input, *model.graph.output)
        if v.type.HasField("tensor_type") and not v.type.tensor_type.HasField("shape")
    )
    return found, shapeless


def check_external_data(path: Path, locations: list[str]) -> None:
    """Refuses models whose external data would be read from outside their folder."""
    folder = path.resolve().parent
    for location in locations:
        normalized = os.path.normpath(location)
        if (
            not location
            or os.path.isabs(location)
            or "\x00" in location
            or normalized.split(os.sep)[0] == ".."
            or not (folder / location).resolve().is_relative_to(folder)
        ):
            raise AdapterError("ARTIFACT_CORRUPT", OUTSIDE_FOLDER)


def normalize_provider(requested: str) -> str:
    name = (requested or "").strip()
    return _SHORT_NAMES.get(name.lower(), name) or CPU


def _create(path: Path, providers: list[str]):
    import onnxruntime as ort

    options = ort.SessionOptions()
    options.log_severity_level = 3
    return ort.InferenceSession(str(path), sess_options=options, providers=providers)


def _open(path: Path, requested: str, factory, shapeless: frozenset) -> Loaded:
    """Creates a session, falling back to CPU with a note when needed."""
    wanted = normalize_provider(requested)
    notes: list[str] = []
    if wanted != CPU:
        try:
            import onnxruntime as ort

            available = ort.get_available_providers()
        except ImportError:
            available = []
        if wanted not in available:
            notes.append(f"{wanted} is not available in this worker; ran on {CPU} instead.")
        else:
            try:
                session = factory(path, [wanted, CPU])
            except Exception:
                notes.append(f"{wanted} could not be initialised for this model; used {CPU}.")
            else:
                active = session.get_providers()
                used = active[0] if active else CPU
                if used != wanted:
                    notes.append(f"{wanted} was not used for this model; ran on {used} instead.")
                return Loaded(session, used, notes, shapeless)
    try:
        session = factory(path, [CPU])
    except MemoryError as error:
        raise AdapterError("RESOURCE_EXHAUSTED", "Not enough memory to load the model.") from error
    except Exception as error:
        detail = " ".join(str(error).split())[:300]
        raise AdapterError(
            "ARTIFACT_CORRUPT", f"ONNX Runtime could not load this model: {detail}"
        ) from error
    return Loaded(session, CPU, notes, shapeless)


class SessionCache:
    """Least-recently-used sessions keyed by (path, mtime, size, provider)."""

    def __init__(self, capacity: int = SESSION_CACHE_SIZE, factory=_create):
        self._capacity = capacity
        self._factory = factory
        self._items: OrderedDict[tuple, Loaded] = OrderedDict()
        self._lock = threading.Lock()

    def get(self, path: str, provider: str = "") -> Loaded:
        try:
            import onnxruntime  # noqa: F401
        except ImportError as error:
            raise AdapterError(
                "DEPENDENCY_MISSING", "ONNX Runtime is not installed in the worker environment."
            ) from error
        try:
            import onnx  # noqa: F401
        except ImportError as error:
            raise AdapterError(
                "DEPENDENCY_MISSING", "The 'onnx' package is not installed in the worker."
            ) from error
        file = resolve_model(path)
        try:
            stat = file.stat()
        except OSError as error:
            raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error
        key = (str(file), stat.st_mtime_ns, stat.st_size, normalize_provider(provider))
        with self._lock:
            hit = self._items.get(key)
            if hit is not None:
                self._items.move_to_end(key)
                return hit
            locations, shapeless = scan_model(file)
            check_external_data(file, locations)
            loaded = _open(file, provider, self._factory, shapeless)
            self._items[key] = loaded
            while len(self._items) > self._capacity:
                self._items.popitem(last=False)
            return loaded

    def clear(self) -> None:
        with self._lock:
            self._items.clear()

    def keys(self) -> list[tuple]:
        with self._lock:
            return list(self._items)


CACHE = SessionCache()
