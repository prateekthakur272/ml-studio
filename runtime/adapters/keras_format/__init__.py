"""Keras / HDF5 adapter: `.h5` and `.hdf5` (Keras 2 `model.save`, `save_weights`,
any HDF5 of arrays) and `.keras` (Keras 3, a zip holding `config.json` and
`model.weights.h5`).

Weights only. Nothing in the file is executed: Keras's own loader rebuilds
layers from the configuration, which can name Lambda layers holding code; this
reader only lists arrays and summarises the configuration as text. External
links and virtual or external-storage datasets are refused, so a file cannot
make the reader open other files.
"""

import contextlib
import json
import os
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from adapters import format_support as fs
from adapters.base.errors import AdapterError
from adapters.base.tensors import accumulate_stats, tensor_record, values_to_json

HDF5_MAGIC = b"\x89HDF\r\n\x1a\n"
CONFIG_MEMBER = "config.json"
WEIGHTS_MEMBER = "model.weights.h5"
MAX_CONFIG_BYTES = 16 * 1024 * 1024
MAX_DEPTH = 32
MAX_OBJECTS = 1_000_000
MAX_LAYERS_SHOWN = 500
MAX_TEXT = 200
# Legacy `model.save` files keep the weights under this group.
LEGACY_PREFIX = "model_weights/"


@dataclass(frozen=True)
class Entry:
    name: str
    path: str
    shape: list[int]
    dtype: str
    byte_size: int


@dataclass(frozen=True)
class Catalog:
    size: int
    container: str  # "h5" | "keras"
    entries: list[Entry]
    index: dict[str, Entry]
    details: dict[str, Any]
    warnings: list[str]


_CACHE = fs.SmallCache()


def _corrupt(message: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", message)


def _is_zip(path: str) -> bool:
    return fs.sniff_bytes(path, 4)[:2] == b"PK"


def _keras_zip(path: str) -> bool:
    try:
        with zipfile.ZipFile(path) as archive:
            names = set(archive.namelist())
    except (zipfile.BadZipFile, OSError):
        return False
    return CONFIG_MEMBER in names and WEIGHTS_MEMBER in names


@contextlib.contextmanager
def _open(path: str):
    """Yields `(hdf5 file, zip archive or None)`. Closed on exit."""
    import h5py

    archive = stream = handle = None
    try:
        if _is_zip(path):
            archive = zipfile.ZipFile(path)
            stream = archive.open(WEIGHTS_MEMBER)
            handle = h5py.File(stream, "r")
        else:
            handle = h5py.File(path, "r")
        yield handle, archive
    except AdapterError:
        raise
    except Exception as error:  # h5py raises many kinds on damaged files
        raise _corrupt("The file is not a readable Keras or HDF5 file.") from error
    finally:
        for closable in (handle, stream, archive):
            if closable is not None:
                with contextlib.suppress(Exception):
                    closable.close()


def _text(value: Any) -> str:
    if isinstance(value, bytes):
        value = value.decode("utf-8", "replace")
    return str(value)[:MAX_TEXT]


def _walk(group, prefix: str, depth: int, found: list, skipped: dict, budget: list) -> None:
    import h5py

    if depth > MAX_DEPTH:
        skipped["deep"] += 1
        return
    for key in group.keys():
        budget[0] += 1
        if budget[0] > MAX_OBJECTS:
            raise _corrupt("The file holds more than a million objects.")
        link = group.get(key, getlink=True)
        if isinstance(link, h5py.ExternalLink):
            raise _corrupt("The file links to data in other files, which is not read.")
        if isinstance(link, h5py.SoftLink):
            continue  # a second name for something listed elsewhere, or a loop
        item = group.get(key)
        path = f"{prefix}{key}"
        if isinstance(item, h5py.Group):
            _walk(item, path + "/", depth + 1, found, skipped, budget)
        elif isinstance(item, h5py.Dataset):
            if item.is_virtual or item.external:
                raise _corrupt("The file stores data outside itself, which is not read.")
            dtype = item.dtype.name
            if item.dtype.kind not in "fiub" or dtype not in fs.PLAIN_DTYPES:
                skipped["type"] += 1
                continue
            found.append((path, [int(d) for d in item.shape], dtype))


def _config(handle, archive) -> dict[str, Any] | None:
    """The model configuration as a dict, or None when there is none."""
    raw = None
    if archive is not None:
        info = archive.getinfo(CONFIG_MEMBER)
        if info.file_size > MAX_CONFIG_BYTES:
            return None
        raw = archive.read(CONFIG_MEMBER)
    elif "model_config" in handle.attrs:
        raw = handle.attrs["model_config"]
    if raw is None:
        return None
    if isinstance(raw, bytes):
        raw = raw.decode("utf-8", "replace")
    try:
        document = json.loads(raw) if len(raw) <= MAX_CONFIG_BYTES else None
    except (ValueError, RecursionError):
        return None
    return document if isinstance(document, dict) else None


def _name_of(name: Any) -> str:
    return name[:MAX_TEXT] if isinstance(name, str) else ""


def _described(document: dict[str, Any] | None) -> dict[str, Any]:
    if not document:
        return {}
    config = document.get("config")
    config = config if isinstance(config, dict) else {}
    layers = config.get("layers")
    layers = layers if isinstance(layers, list) else []
    shown, kinds = [], {}
    for layer in layers:
        if not isinstance(layer, dict):
            continue
        kind = _name_of(layer.get("class_name"))
        inner = layer.get("config")
        name = _name_of(inner.get("name")) if isinstance(inner, dict) else ""
        kinds[kind] = kinds.get(kind, 0) + 1
        if len(shown) < MAX_LAYERS_SHOWN:
            shown.append({"name": name, "class": kind})
    return {
        "model_class": _name_of(document.get("class_name")),
        "model_name": _name_of(config.get("name")),
        "layer_count": len(layers),
        "layers": shown,
        "layer_types": dict(sorted(kinds.items(), key=lambda kv: -kv[1])),
    }


def _training(handle) -> dict[str, str]:
    raw = handle.attrs.get("training_config")
    if raw is None:
        return {}
    try:
        document = json.loads(
            raw if isinstance(raw, str) else bytes(raw).decode("utf-8", "replace")
        )
    except (ValueError, RecursionError, TypeError):
        return {}
    if not isinstance(document, dict):
        return {}
    result = {}
    optimizer = document.get("optimizer_config")
    if isinstance(optimizer, dict):
        result["optimizer"] = _name_of(optimizer.get("class_name"))
    loss = document.get("loss")
    if isinstance(loss, str):
        result["loss"] = loss[:MAX_TEXT]
    elif isinstance(loss, dict):
        result["loss"] = _name_of(loss.get("class_name"))
    return {k: v for k, v in result.items() if v}


def _build(path: str) -> Catalog:
    size = os.stat(path).st_size
    with _open(path) as (handle, archive):
        found: list = []
        skipped = {"deep": 0, "type": 0}
        _walk(handle, "", 0, found, skipped, [0])
        entries, index = [], {}
        for hdf5_path, shape, dtype in found:
            shown = hdf5_path.removeprefix(LEGACY_PREFIX)
            name = shown.replace("/", ".")
            if name in index:  # two paths that flatten to one name
                name = f"{name}#{len(entries)}"
            numel = fs.checked_numel(shape)
            entry = Entry(name, hdf5_path, shape, dtype, numel * fs.itemsize_of(dtype))
            entries.append(entry)
            index[name] = entry
        details: dict[str, Any] = {"container": "keras" if archive else "h5"}
        details.update(_described(_config(handle, archive)))
        if archive is not None:
            try:
                meta = json.loads(archive.read("metadata.json"))
            except (KeyError, ValueError):
                meta = {}
            if isinstance(meta, dict):
                details["keras_version"] = _name_of(meta.get("keras_version"))
                details["saved"] = _name_of(meta.get("date_saved"))
        else:
            for attribute in ("keras_version", "backend"):
                if attribute in handle.attrs:
                    details[attribute] = _text(handle.attrs[attribute])
            details.update(_training(handle))
    warnings = []
    if skipped["type"]:
        warnings.append(f"{skipped['type']} dataset(s) of a non-numeric type were left out.")
    if skipped["deep"]:
        warnings.append("Groups nested deeper than 32 levels were left out.")
    if not entries:
        warnings.append("The file holds no numeric arrays.")
    return Catalog(size, details["container"], entries, index, details, warnings)


def _catalog(path: str) -> Catalog:
    return _CACHE.get(fs.file_key(path), lambda: _build(path))


class KerasAdapter:
    id = "keras"
    display_name = "Keras / HDF5"
    extensions = (".h5", ".hdf5", ".keras")
    supports_inference = False

    def available(self) -> tuple[bool, str | None]:
        try:
            import h5py  # noqa: F401
            import numpy  # noqa: F401
        except ImportError as error:
            return False, f"The '{error.name}' package is not installed."
        return True, None

    def sniff(self, path: str) -> bool:
        head = fs.sniff_bytes(path, 8)
        if head == HDF5_MAGIC:
            return True
        return head[:2] == b"PK" and _keras_zip(path)

    def inspect(self, path: str) -> dict[str, Any]:
        catalog = _catalog(path)
        return fs.weights_inspect(
            format_id=self.id,
            name=catalog.details.get("model_name") or Path(path).stem,
            size=catalog.size,
            warnings=catalog.warnings,
            framework="keras",
            framework_version=catalog.details.get("keras_version", ""),
        )

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        catalog = _catalog(path)
        tensors = [
            tensor_record(e.name, e.shape, e.dtype, e.dtype, e.byte_size) for e in catalog.entries
        ]
        ir = fs.weights_only_ir(
            name=catalog.details.get("model_name") or Path(path).stem,
            source_format=self.id,
            tensors=tensors,
            warnings=catalog.warnings,
            format_details=catalog.details,
            framework="keras",
            framework_version=catalog.details.get("keras_version") or None,
        )
        return ir, catalog.size

    @staticmethod
    def _entry(path: str, name: str) -> Entry:
        entry = _catalog(path).index.get(name)
        if entry is None:
            raise fs.not_found_tensor()
        return entry

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        import numpy as np

        entry = self._entry(path, name)
        starts, lengths = fs.slice_bounds(entry.shape, starts, lengths)
        with _open(path) as (handle, _):
            dataset = handle[entry.path]
            if not entry.shape:
                values = np.asarray(dataset[()])
            elif 0 in lengths:
                values = np.zeros(lengths, dtype=dataset.dtype)
            else:
                window = tuple(slice(s, s + n) for s, n in zip(starts, lengths, strict=True))
                values = np.asarray(dataset[window])
        return {
            "dtype": entry.dtype,
            "shape": lengths,
            "values": values_to_json(values),
            "exact": True,
            "note": fs.conversion_note(entry.dtype),
        }

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict[str, Any]:
        import numpy as np

        entry = self._entry(path, name)
        numel = fs.checked_numel(entry.shape)
        with _open(path) as (handle, _):
            dataset = handle[entry.path]
            row = max(1, numel // entry.shape[0]) if entry.shape and entry.shape[0] else 1

            def read(first: int, count: int):
                if not entry.shape:
                    return np.asarray(dataset[()]).reshape(1)
                if len(entry.shape) == 1:
                    return np.asarray(dataset[first : first + count])
                low = first // row
                high = (first + count - 1) // row + 1
                block = np.asarray(dataset[low:high]).reshape(-1)
                return block[first - low * row : first - low * row + count]

            return accumulate_stats(fs.stream_chunks(read, numel), numel, is_active=is_active)


ADAPTER = KerasAdapter()
