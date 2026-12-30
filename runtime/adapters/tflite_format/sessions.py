"""LiteRT interpreters: a small LRU cache, one run at a time per interpreter.

Interpreters use the built-in operators only. No delegate and no custom-operator
library is ever loaded.

LiteRT aborts the whole process on some damaged models (failed internal checks),
so each model is first tried once, on zeros, in a child process. That cannot
catch a crash that depends on the input, only the ones the file itself causes.
"""

import subprocess
import sys
import threading
from collections import OrderedDict
from dataclasses import dataclass, field
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.onnx_runtime.common import MAX_TENSOR_BYTES
from adapters.tflite_format import flat

CACHE_SIZE = 2
MAX_STATIC_BYTES = 4 * 1024**3  # activations the interpreter would have to allocate
CPU = "CPUExecutionProvider"
PROBE_TIMEOUT = 30.0
CRASHED = (
    "LiteRT stopped unexpectedly while trying this model, so it will not be run. "
    "The file is probably damaged."
)
# Runs in its own process: an ordinary error there is left for the real load to
# report; only the process dying matters.
PROBE_FLAG = "--probe-tflite"
PROBE_SCRIPT = """
import sys
import numpy as np
from ai_edge_litert.interpreter import Interpreter
try:
    model = Interpreter(model_path=sys.argv[1])
    model.allocate_tensors()
    for item in model.get_input_details():
        model.set_tensor(item["index"], np.zeros(item["shape"], item["dtype"]))
    model.invoke()
except Exception:
    pass
"""


@dataclass
class Loaded:
    """An interpreter, the model it was made from and the lock that guards it."""

    interpreter: object
    model: flat.Model
    inputs: list  # {name, dtype, shape, index, quantization}
    outputs: list
    lock: threading.Lock = field(default_factory=threading.Lock)
    stale: bool = False  # a failed run may have left it half resized


def _create(path: str):
    try:
        from ai_edge_litert.interpreter import Interpreter
    except ImportError as error:
        raise AdapterError(
            "DEPENDENCY_MISSING", "LiteRT (ai-edge-litert) is not installed in the worker."
        ) from error
    interpreter = Interpreter(model_path=path)
    interpreter.allocate_tensors()
    return interpreter


def probe_command(path: str) -> list[str]:
    """How to start the trial run: Python running the script, or, in the built runtime (which has no
    `-c`), a copy of itself that `run_service.py` turns into the same run."""
    if getattr(sys, "frozen", False):
        return [sys.executable, PROBE_FLAG, path]
    return [sys.executable, "-I", "-c", PROBE_SCRIPT, path]


def probe(path: str) -> None:
    """Refuses a model whose trial run kills the process that tries it."""
    try:
        done = subprocess.run(
            probe_command(path),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=PROBE_TIMEOUT,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return  # no child process, or a very slow model: load it as usual
    # A signal (negative on POSIX) or a Windows exception status, not a Python error.
    if done.returncode < 0 or done.returncode >= 0xC0000000:
        raise AdapterError("ARTIFACT_CORRUPT", CRASHED)


def _refusal(model: flat.Model, error: Exception) -> AdapterError:
    custom = model.custom_operators
    if custom:
        shown = ", ".join(custom[:5])
        return AdapterError(
            "UNSUPPORTED_FORMAT",
            f"This model needs custom operators ({shown}) that ML Studio does not load, so it "
            "cannot be run. Its graph can still be inspected.",
        )
    detail = " ".join(str(error).split())[:300]
    return AdapterError("ARTIFACT_CORRUPT", f"LiteRT could not load this model: {detail}")


def _signature_names(model: flat.Model, side: str, indices: list) -> dict[int, str]:
    """Signature names for the main graph's tensors, when one signature covers them all."""
    candidates = sorted(
        (s for s in model.signatures if s.subgraph == 0),
        key=lambda s: s.key != "serving_default",
    )
    for signature in candidates:
        names = {index: name for name, index in getattr(signature, side)}
        if set(indices) <= set(names) and len({names[i] for i in indices}) == len(indices):
            return names
    return {}


def describe_tensors(model: flat.Model, side: str) -> list[dict]:
    """The main graph's inputs or outputs, named as the signature names them."""
    graph = model.graphs[0]
    indices = graph.inputs if side == "inputs" else graph.outputs
    names = _signature_names(model, side, indices)
    result, used = [], set()
    for index in indices:
        tensor = graph.tensors[index]
        name = names.get(index) or tensor.name or f"tensor_{index}"
        while name in used:
            name = f"{name}~{index}"
        used.add(name)
        result.append(
            {
                "name": name,
                "dtype": tensor.dtype,
                "shape": list(tensor.signature),
                "index": index,
                "quantization": tensor.quantization,
            }
        )
    return result


def _check_size(model: flat.Model) -> None:
    total = sum(
        t.numel * max(t.itemsize, 1) for g in model.graphs for t in g.tensors if not t.constant
    )
    inputs = model.graphs[0]
    largest = max((inputs.tensors[i].numel for i in inputs.inputs), default=0)
    if total > MAX_STATIC_BYTES or largest > MAX_TENSOR_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "This model is too large to run here.")


class InterpreterCache:
    """Least-recently-used interpreters keyed by (path, mtime, size)."""

    def __init__(self, capacity: int = CACHE_SIZE, factory=_create, check=probe):
        self._capacity = capacity
        self._factory = factory
        self._check = check
        self._items: OrderedDict[tuple, Loaded] = OrderedDict()
        self._lock = threading.Lock()

    def get(self, path: str) -> Loaded:
        file = Path(path)
        if not file.is_absolute() or not file.is_file():
            raise AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")
        stat = file.stat()
        key = (str(file), stat.st_mtime_ns, stat.st_size)
        with self._lock:
            hit = self._items.get(key)
            if hit is not None:
                self._items.move_to_end(key)
                return hit
            model = flat.read_model(path)
            _check_size(model)
            self._check(str(file))
            try:
                interpreter = self._factory(str(file))
            except AdapterError:
                raise
            except MemoryError as error:
                raise AdapterError(
                    "RESOURCE_EXHAUSTED", "Not enough memory to load the model."
                ) from error
            except Exception as error:
                raise _refusal(model, error) from error
            loaded = Loaded(
                interpreter,
                model,
                describe_tensors(model, "inputs"),
                describe_tensors(model, "outputs"),
            )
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


CACHE = InterpreterCache()
