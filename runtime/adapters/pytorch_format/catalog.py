"""Turns what the pickle describes into a named list of tensors.

The walk is iterative, skips cycles and has a visit budget, so shared or
self-referencing structures from a hostile file cannot make it recurse or blow up.
"""

import math
import threading
from collections import OrderedDict
from dataclasses import dataclass, field
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.base.tensors import MAX_TENSORS
from adapters.pytorch_format.archive import Archive, resolve_file
from adapters.pytorch_format.pickle_reader import (
    UNSAFE,
    Opaque,
    PDict,
    TensorRef,
    corrupt,
    read_pickle,
    read_structure,
)

MAX_VISITS = 5_000_000
MAX_NESTING = 200
MAX_NAME = 4096
MAX_LISTED = 100  # top_level_keys and non_tensor_entries
MAX_TEXT = 200
CACHE_SIZE = 2
CHECKPOINT_KEYS = frozenset(
    {
        "args",
        "epoch",
        "global_step",
        "hyper_parameters",
        "lr_scheduler",
        "model",
        "model_state_dict",
        "optimizer",
        "optimizer_state_dict",
        "pytorch-lightning_version",
        "scheduler",
        "state_dict",
        "step",
    }
)
# Attributes of a pickled torch module that hold its layers and tensors: not part of a name.
MODULE_PARTS = frozenset({"_modules", "_parameters", "_buffers"})
MAX_SHOWN_CLASSES = 12
PICKLED_MODEL_WARNING = (
    "This file stores whole Python objects ({classes}). They were not loaded or run: only its "
    "structure and tensors are listed, and the model cannot be run from it."
)
RISKY_WARNING = (
    "It refers to {names}. Loading this file with torch.load would run code from it. "
    "Do not load it unless you trust where it came from."
)
TORCHSCRIPT_WARNING = (
    "This is a TorchScript archive. Only its stored tensors are listed: the graph is not shown "
    "and the model cannot be run."
)


@dataclass
class Catalog:
    tensors: dict[str, TensorRef]
    details: dict
    warnings: list[str] = field(default_factory=list)
    torchscript: bool = False
    byte_order: str = "little"


def _label(key) -> str:
    if isinstance(key, str):
        return key
    if isinstance(key, bool | int | float):
        return str(key)
    return "?"


def _children(value):
    """(label, child) pairs of a container, or None when it is not one."""
    if isinstance(value, Opaque):
        value = value.state
    if isinstance(value, PDict):
        return ((_label(k), v) for k, v in value.pairs())
    if isinstance(value, list | tuple):
        return ((str(i), v) for i, v in enumerate(value))
    return None


class _Walker:
    def __init__(self, module_tree: bool = False):
        # A pickled model: `model._modules.0._parameters.weight` is shown as `model.0.weight`.
        self.module_tree = module_tree
        self.tensors: dict[str, TensorRef] = {}
        self.omitted = 0
        self.visits = 0
        self._suffixes: dict[str, int] = {}

    def add(self, name: str, tensor: TensorRef) -> None:
        if len(self.tensors) >= MAX_TENSORS:
            self.omitted += 1
            return
        if name in self.tensors:
            number = self._suffixes.get(name, 1)
            while f"{name}~{number + 1}" in self.tensors:
                number += 1
            self._suffixes[name] = number + 1
            name = f"{name}~{number + 1}"
        self.tensors[name] = tensor

    def walk(self, root, prefix: str, top_counts: dict | None = None) -> None:
        """Adds every tensor under `root`. `top_counts` collects them per top key."""
        if isinstance(root, TensorRef):
            self.add(prefix or "tensor", root)
            return
        first = _children(root)
        if first is None:
            return
        active = {id(root)}
        frames = [(first, id(root), prefix)]
        top = None
        while frames:
            children, ident, path = frames[-1]
            entry = next(children, None)
            if entry is None:
                frames.pop()
                active.discard(ident)
                continue
            self.visits += 1
            if self.visits > MAX_VISITS:
                raise corrupt("its structure is too large")
            label, value = entry
            if len(frames) == 1:
                top = label
            if not isinstance(value, TensorRef | PDict | list | tuple | Opaque):
                continue
            skip = self.module_tree and label in MODULE_PARTS
            name = path if skip else (f"{path}.{label}" if path else label)
            if len(name) > MAX_NAME:
                raise corrupt("a tensor name is implausibly long")
            if isinstance(value, TensorRef):
                self.add(name, value)
                if top_counts is not None:
                    top_counts[top] = top_counts.get(top, 0) + 1
                continue
            below = _children(value)
            if below is None or id(value) in active:
                continue
            if len(frames) >= MAX_NESTING:
                raise corrupt("it is nested too deeply")
            active.add(id(value))
            frames.append((below, id(value), name))


def _layout(root) -> str:
    if not isinstance(root, PDict):
        return "checkpoint"
    values = [v for _, v in root.pairs()]
    if all(isinstance(v, TensorRef) for v in values):
        return "state_dict"
    if any(k in CHECKPOINT_KEYS for k, _ in root.pairs() if isinstance(k, str)):
        return "checkpoint"
    if all(isinstance(v, TensorRef | PDict) for v in values):
        return "nested_state_dict"
    return "checkpoint"


def _summary(value, tensors: int):
    """A bounded, JSON-safe description of a top-level entry that is not a tensor."""
    if value is None or isinstance(value, bool):
        return value
    if isinstance(value, int):
        return value if -(2**63) <= value < 2**63 else "(a very large integer)"
    if isinstance(value, float):
        if math.isfinite(value):
            return value
        return "nan" if math.isnan(value) else ("inf" if value > 0 else "-inf")
    if isinstance(value, str):
        return value if len(value) <= MAX_TEXT else value[:MAX_TEXT] + "..."
    if isinstance(value, bytes):
        return {"type": "bytes", "length": len(value)}
    if isinstance(value, PDict):
        return {"type": "dict", "items": len(value), "tensors": tensors}
    if isinstance(value, list | tuple):
        return {"type": "list", "items": len(value), "tensors": tensors}
    return {"type": "object"}


def _plural(count: int, noun: str) -> str:
    return f"{count} {noun}{'' if count == 1 else 's'}"


def _finish(archive: Archive, walker: _Walker, details: dict) -> Catalog:
    warnings = []
    if archive.torchscript:
        warnings.append(TORCHSCRIPT_WARNING)
    if walker.omitted:
        warnings.append(
            f"Only the first {MAX_TENSORS:,} tensors are listed; {walker.omitted:,} were left out."
        )
    sizes: dict[str, int | None] = {}
    users: dict[str, int] = {}
    missing = outside = 0
    for tensor in walker.tensors.values():
        key = tensor.storage.key
        if key not in sizes:
            sizes[key] = archive.storage_size(key)
        users[key] = users.get(key, 0) + 1
        if sizes[key] is None:
            missing += 1
        elif not tensor.in_bounds or sizes[key] < (tensor.max_index + 1) * tensor.dtype.itemsize:
            outside += 1
    if missing:
        warnings.append(f"The data of {_plural(missing, 'tensor')} is missing from the archive.")
    if outside:
        warnings.append(f"{_plural(outside, 'tensor')} extend past the stored data.")
    shared = sum(1 for n in users.values() if n > 1)
    if shared:
        details["shared_storages"] = shared
    details["archive_name"] = archive.archive_name[:MAX_TEXT]
    details["byte_order"] = archive.byte_order
    return Catalog(walker.tensors, details, warnings, archive.torchscript, archive.byte_order)


def _read_torchscript(archive: Archive) -> Catalog:
    walker = _Walker()
    for member, prefix in (("data.pkl", ""), ("constants.pkl", "constants")):
        if archive.has(member):
            root = read_pickle(archive.read_pickle_bytes(member), lenient=True)
            walker.walk(root, prefix)
    details = {"layout": "torchscript", "top_level_keys": [], "non_tensor_entries": {}}
    return _finish(archive, walker, details)


def build(path: str) -> Catalog:
    with Archive(path) as archive:
        if archive.torchscript:
            return _read_torchscript(archive)
        data = archive.read_pickle_bytes("data.pkl")
        classes: dict[str, int] = {}
        risky: list[str] = []
        first_refusal: AdapterError | None = None
        try:
            root = read_pickle(data)
        except AdapterError as error:
            if error.code != UNSAFE:
                raise
            # Whole Python objects (a full model, an Ultralytics checkpoint). Reading their
            # structure runs nothing: unknown classes are inert records. If that fails too,
            # the first refusal stands.
            first_refusal = error
            try:
                root, classes, risky = read_structure(data)
            except AdapterError:
                raise error from None
        walker = _Walker(module_tree=bool(classes))
        counts: dict = {}
        walker.walk(root, "", counts)
        keys, entries = [], {}
        if isinstance(root, PDict):
            for key, value in root.pairs():
                label = _label(key)[:MAX_TEXT]
                if len(keys) < MAX_LISTED:
                    keys.append(label)
                if not isinstance(value, TensorRef) and len(entries) < MAX_LISTED:
                    entries[label] = _summary(value, counts.get(_label(key), 0))
        details = {"layout": _layout(root), "top_level_keys": keys, "non_tensor_entries": entries}
        if classes:
            details["layout"] = "pickled_model"
            details["classes"] = dict(sorted(classes.items(), key=lambda kv: -kv[1])[:MAX_LISTED])
            if risky:
                details["risky_references"] = risky
        if classes and risky and not walker.tensors:
            # Nothing to show but a request to run code: that is refused, with the names.
            raise first_refusal
        catalog = _finish(archive, walker, details)
        if classes:
            shown = list(classes)[:MAX_SHOWN_CLASSES]
            more = len(classes) - len(shown)
            names = ", ".join(shown) + (f" and {more} more" if more > 0 else "")
            catalog.warnings.insert(0, PICKLED_MODEL_WARNING.format(classes=names))
            if risky:
                catalog.warnings.insert(1, RISKY_WARNING.format(names=", ".join(risky)))
        return catalog


class CatalogCache:
    """The last few catalogs, keyed by (path, mtime, size). Holds no open file."""

    def __init__(self, capacity: int = CACHE_SIZE):
        self._capacity = capacity
        self._items: OrderedDict[tuple, Catalog] = OrderedDict()
        self._lock = threading.Lock()

    def get(self, path: str) -> Catalog:
        file: Path = resolve_file(path)
        try:
            stat = file.stat()
        except OSError as error:
            raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error
        key = (str(file), stat.st_mtime_ns, stat.st_size)
        with self._lock:
            hit = self._items.get(key)
            if hit is not None:
                self._items.move_to_end(key)
                return hit
            catalog = build(path)
            self._items[key] = catalog
            while len(self._items) > self._capacity:
                self._items.popitem(last=False)
            return catalog

    def clear(self) -> None:
        with self._lock:
            self._items.clear()


CACHE = CatalogCache()
