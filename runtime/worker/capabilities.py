"""What this worker can actually do. Installed frameworks are not support."""

from importlib import metadata

from adapters import onnx_runtime, registry

_INFERENCE = (
    ("inference.run", "run"),
    ("inference.image", "image"),
    ("inference.text", "text"),
    ("inference.camera", "camera"),
)
_FRAMEWORKS = ("onnx", "safetensors", "torch")


def operations() -> list[str]:
    """Playground features are listed only when their packages are installed.
    The list is global: whether a given file can run is decided per file."""
    found = ["diagnostics.self_test"]
    found += [name for name, feature in _INFERENCE if onnx_runtime.feature_available(feature)]
    found += [f"format.{format_id}.unavailable" for format_id in registry.unavailable_formats()]
    return found


def supported_formats() -> list[str]:
    """Formats whose adapter imports and can run here. Adapters import their
    heavy packages only when a file is read."""
    return registry.available_formats()


def installed_frameworks() -> list[str]:
    """Read from package metadata, so nothing is imported or executed."""
    found = []
    for name in _FRAMEWORKS:
        try:
            found.append(f"{name} {metadata.version(name)}")
        except metadata.PackageNotFoundError:
            pass
    return found
