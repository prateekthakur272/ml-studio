"""Loads a pickled model file and writes what is in it as plain data.

Loading a pickle runs the code in it, which is why this only runs in the
sandbox the runtime builds around it (services/pickle_loader.py), after the
user said yes. What comes out is not code: every array in the object as a
SafeTensors file, and the settings it carried (a training run's arguments, an
estimator's parameters) as text in that file's metadata.

Run as `export.py load --input FILE`. One last line of output says what went
wrong; the exit code is non-zero then.
"""

import argparse
import json
import struct
import sys
from pathlib import Path

MAX_DEPTH = 12
MAX_TENSORS = 200_000
MAX_PARAMS = 150
MAX_TEXT = 1000
TORCH_SUFFIXES = {".pt", ".pth", ".bin", ".ckpt"}


def fail(message: str) -> None:
    print(message, flush=True)
    sys.exit(1)


def load(path: Path):
    """The object in the file: with torch for its files, else with joblib."""
    errors = []
    if path.suffix.lower() in TORCH_SUFFIXES:
        try:
            import torch

            return torch.load(path, map_location="cpu", weights_only=False)
        except ModuleNotFoundError as error:
            fail(
                f"This file needs the Python package '{error.name}', which is not in this "
                "project's Python environment. Add it in Python packages, then try again."
            )
        except Exception as error:  # a file that is not a torch file falls through
            errors.append(f"{type(error).__name__}: {error}")
    try:
        import joblib

        return joblib.load(path)
    except ModuleNotFoundError as error:
        fail(
            f"This file needs the Python package '{error.name}', which is not in this "
            "project's Python environment. Add it in Python packages, then try again."
        )
    except Exception as error:
        errors.append(f"{type(error).__name__}: {error}")
    fail("The file could not be loaded: " + (errors[0] if errors else "unknown")[:300])


def short(value) -> str:
    text = repr(value)
    return text if len(text) <= MAX_TEXT else text[: MAX_TEXT - 1] + "…"


class Collector:
    def __init__(self):
        import numpy

        try:
            import torch
        except ModuleNotFoundError:  # a scikit-learn pickle needs no torch
            torch = None
        self.np, self.torch = numpy, torch
        self.tensors: dict[str, object] = {}
        self.params: dict[str, str] = {}
        self.skipped = 0
        self._seen: set[int] = set()

    def name(self, prefix: str, key) -> str:
        key = str(key)
        return f"{prefix}.{key}" if prefix else key

    def add_tensor(self, name: str, value) -> None:
        if len(self.tensors) >= MAX_TENSORS:
            self.skipped += 1
            return
        original, number = name, 1
        while name in self.tensors:
            number += 1
            name = f"{original}#{number}"
        self.tensors[name] = value

    def param(self, name: str, value) -> None:
        if len(self.params) < MAX_PARAMS:
            self.params[name] = short(value)
        else:
            self.skipped += 1

    def walk(self, value, prefix: str = "", depth: int = 0) -> None:
        torch, np = self.torch, self.np
        if torch is not None and isinstance(value, torch.Tensor):
            if value.is_complex() or value.dtype in (torch.qint8, torch.quint8):
                self.param(prefix, f"<{value.dtype} tensor of shape {list(value.shape)}>")
            else:
                self.add_tensor(prefix or "tensor", value.detach().cpu())
            return
        if isinstance(value, np.ndarray):
            if value.dtype.kind in "fiub":
                self.add_tensor(prefix or "array", value)
            else:
                self.param(prefix, f"<array of {value.dtype}, shape {list(value.shape)}>")
            return
        if isinstance(value, (bool, int, float, str, bytes, type(None), np.generic)):
            self.param(prefix, value)
            return
        if id(value) in self._seen or depth >= MAX_DEPTH:
            return
        self._seen.add(id(value))
        if torch is not None and isinstance(value, torch.nn.Module):
            self.param(self.name(prefix, "__class__"), type(value).__name__)
            self.walk(dict(value.state_dict()), prefix, depth + 1)
            return
        if isinstance(value, dict):
            for key, item in value.items():
                self.walk(item, self.name(prefix, key), depth + 1)
            return
        if isinstance(value, (list, tuple)):
            if len(value) > 2000:
                self.param(prefix, f"<{type(value).__name__} of {len(value)} items>")
                return
            for index, item in enumerate(value):
                self.walk(item, self.name(prefix, index), depth + 1)
            return
        # Any other object: argparse.Namespace, an estimator, a config class.
        state = getattr(value, "__dict__", None)
        if isinstance(state, dict):
            self.param(self.name(prefix, "__class__"), type(value).__qualname__)
            for key, item in state.items():
                self.walk(item, self.name(prefix, key), depth + 1)
        else:
            self.param(prefix, f"<{type(value).__qualname__}>")


def dtype_name(torch, array) -> str | None:
    table = {
        "float64": "F64", "float32": "F32", "float16": "F16", "bfloat16": "BF16",
        "int64": "I64", "int32": "I32", "int16": "I16", "int8": "I8",
        "uint64": "U64", "uint32": "U32", "uint16": "U16", "uint8": "U8", "bool": "BOOL",
    }  # fmt: skip
    return table.get(str(array.dtype).replace("torch.", ""))


def payload(torch, array) -> bytes:
    """The raw bytes of a tensor or array, in row-major order."""
    if torch is not None and isinstance(array, torch.Tensor):
        flat = array.contiguous().reshape(-1)
        if flat.numel() == 0:
            return b""
        return flat.view(torch.uint8).numpy().tobytes()
    return array.tobytes(order="C")


def write_safetensors(path: Path, collector: Collector, source: Path, kind: str) -> int:
    torch = collector.torch
    header: dict[str, object] = {}
    chunks: list[bytes] = []
    offset = 0
    for name, array in collector.tensors.items():
        code = dtype_name(torch, array)
        if code is None:
            collector.skipped += 1
            continue
        data = payload(torch, array)
        header[name] = {
            "dtype": code,
            "shape": [int(d) for d in array.shape],
            "data_offsets": [offset, offset + len(data)],
        }
        chunks.append(data)
        offset += len(data)
    if not header:
        fail("There are no arrays of numbers in this file, so there is nothing to show.")
    metadata = {
        "ml_studio": "loaded in a sandbox from a pickled file",
        "source_file": source.name,
        "source_kind": kind,
    }
    for key, text in collector.params.items():
        metadata[f"param.{key}"[:200]] = text
    if collector.skipped:
        metadata["note"] = f"{collector.skipped} item(s) were left out (too many, or not numbers)."
    header["__metadata__"] = metadata
    encoded = json.dumps(header, separators=(",", ":")).encode()
    encoded += b" " * (-len(encoded) % 8)
    with path.open("wb") as file:
        file.write(struct.pack("<Q", len(encoded)))
        file.write(encoded)
        for chunk in chunks:
            file.write(chunk)
    return len(chunks)


def main(argv: list[str]) -> None:
    parser = argparse.ArgumentParser(prog="load")
    parser.add_argument("--input", required=True)
    parser.add_argument("--name", help="the file's own name, for the record")
    args = parser.parse_args(argv)
    source = Path(args.input)
    loaded = load(source)
    collector = Collector()
    collector.walk(loaded)
    count = write_safetensors(
        Path("model.safetensors"),
        collector,
        Path(args.name or source.name),
        type(loaded).__qualname__,
    )
    print(json.dumps({"event": "done", "tensors": count, "params": len(collector.params)}))
