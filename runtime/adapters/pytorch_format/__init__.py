"""PyTorch checkpoints (`.pt`, `.pth`, `.bin`): weights only, nothing is executed.

The pickle inside the archive is read by `pickle_reader`, never by `pickle` or
`torch`. numpy is imported only when tensor values are asked for. See
the limits in `format_support`.
"""

import re
import struct
from importlib.util import find_spec

from adapters.base.errors import AdapterError
from adapters.base.tensors import (
    accumulate_stats,
    normalize_slice,
    tensor_record,
    values_to_json,
)
from adapters.pytorch_format.archive import Archive, is_legacy_header, resolve_file
from adapters.pytorch_format.catalog import CACHE, Catalog
from adapters.pytorch_format.pickle_reader import TensorRef

__all__ = ["ADAPTER", "PyTorchAdapter"]

IR_SCHEMA_VERSION = "1.1"
_FIRST_MEMBER = re.compile(rb"(?:[^/]*/)?(?:data\.pkl|data/0)\Z")


class PyTorchAdapter:
    id = "pytorch"
    display_name = "PyTorch checkpoint"
    extensions = (".pt", ".pth", ".bin")
    supports_inference = False

    def available(self) -> tuple[bool, str | None]:
        if find_spec("numpy") is None:
            return False, "numpy is not installed in the worker."
        return True, None

    def sniff(self, path: str) -> bool:
        """A zip whose first member is `data.pkl` (a TorchScript archive starts
        with `data/0` instead), or a legacy PyTorch file (which is then refused
        with an explanation)."""
        try:
            with open(path, "rb") as file:
                head = file.read(30)
                if is_legacy_header(head):
                    return True
                if len(head) < 30 or head[:4] != b"PK\x03\x04":
                    return False
                length = struct.unpack_from("<H", head, 26)[0]
                name = file.read(min(length, 4096))
        except OSError:
            return False
        return _FIRST_MEMBER.match(name) is not None

    def _catalog(self, path: str) -> Catalog:
        return CACHE.get(path)

    def convert(self, path: str) -> tuple[dict, int]:
        catalog = self._catalog(path)
        file = resolve_file(path)
        records = [
            tensor_record(
                name,
                list(t.shape),
                t.dtype.canonical,
                t.dtype.source,
                t.numel * t.dtype.itemsize,
            )
            for name, t in catalog.tensors.items()
        ]
        graph = {
            "id": "main",
            "name": file.stem,
            "parent_node": None,
            "inputs": [],
            "outputs": [],
            "initializers": records,
            "values": [],
            "nodes": [],
            "edges": [],
        }
        model = {
            "name": file.stem,
            "source_format": "pytorch",
            "framework": "PyTorch",
            "framework_version": None,
            "opsets": {},
            "support_level": "partial" if catalog.warnings else "full",
            "warnings": list(catalog.warnings),
            "format_details": catalog.details,
            "graphs": [graph],
        }
        return {"schema_version": IR_SCHEMA_VERSION, "model": model}, file.stat().st_size

    def inspect(self, path: str) -> dict:
        catalog = self._catalog(path)
        file = resolve_file(path)
        return {
            "format": "pytorch",
            "artifact_kind": "complete" if catalog.torchscript else "weights_only",
            "model_name": file.stem,
            "framework": "PyTorch",
            "framework_version": "",
            "support_level": "partial" if catalog.warnings else "full",
            "warnings": list(catalog.warnings),
            "size_bytes": file.stat().st_size,
            "node_count": 0,
        }

    def _tensor(self, path: str, name: str) -> TensorRef:
        tensor = self._catalog(path).tensors.get(name)
        if tensor is None:
            raise AdapterError("INVALID_REQUEST", "There is no tensor with that name.")
        return tensor

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict:
        tensor = self._tensor(path, name)
        starts, lengths = normalize_slice(list(tensor.shape), list(starts), list(lengths))
        from adapters.pytorch_format import values

        with Archive(path) as archive:
            array = values.read_slice(archive, tensor, starts, lengths)
        note = ""
        if tensor.dtype.canonical == "bfloat16":
            note = "bfloat16 values are shown as float32, which holds them exactly."
        return {
            "dtype": tensor.dtype.canonical,
            "shape": lengths,
            "values": values_to_json(array),
            "exact": True,
            "note": note,
        }

    def tensor_stats(self, path: str, name: str, is_active=None) -> dict:
        tensor = self._tensor(path, name)
        from adapters.pytorch_format import values

        values.check_readable(tensor)
        with Archive(path) as archive:
            return accumulate_stats(
                values.stats_chunks(archive, tensor), tensor.numel, is_active=is_active
            )


ADAPTER = PyTorchAdapter()
