"""What this worker can actually do. Installed frameworks are not support."""

from importlib import metadata

from adapters import onnx_adapter
from adapters.base import AdapterInfo

ADAPTERS: tuple[AdapterInfo, ...] = (onnx_adapter.INFO,)
OPERATIONS = ("diagnostics.self_test",)
_FRAMEWORKS = ("onnx", "safetensors", "torch")


def supported_formats() -> list[str]:
    return sorted({fmt for a in ADAPTERS if _available(a) for fmt in a.formats})


def _available(adapter: AdapterInfo) -> bool:
    try:
        for name in adapter.required_dependencies:
            metadata.version(name)
    except metadata.PackageNotFoundError:
        return False
    return True


def installed_frameworks() -> list[str]:
    """Read from package metadata, so nothing is imported or executed."""
    found = []
    for name in _FRAMEWORKS:
        try:
            found.append(f"{name} {metadata.version(name)}")
        except metadata.PackageNotFoundError:
            pass
    return found
