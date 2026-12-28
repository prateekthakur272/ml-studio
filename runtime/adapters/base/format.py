"""The interface every model-format adapter implements.

See docs/architecture/formats.md. An adapter lives in its own package that
exposes `ADAPTER`, an object with these members. Nothing here imports heavy
packages; adapters import theirs lazily inside methods.
"""

from collections.abc import Iterator
from typing import Any, Protocol, runtime_checkable

# Format ids used everywhere (proto, IR, capabilities).
FORMAT_IDS = ("onnx", "safetensors", "pytorch", "tflite", "gguf", "numpy", "keras")


@runtime_checkable
class FormatAdapter(Protocol):
    id: str  # one of FORMAT_IDS
    display_name: str
    extensions: tuple[str, ...]  # lowercase, with the dot
    supports_inference: bool

    def available(self) -> tuple[bool, str | None]:
        """(True, None), or (False, reason). A cheap dependency check."""

    def sniff(self, path: str) -> bool:
        """Does this file look like this format? Reads at most 64 KiB and never
        executes or fully parses anything."""

    def inspect(self, path: str) -> dict[str, Any]:
        """The InspectArtifactResponse fields: format, artifact_kind, model_name,
        framework, framework_version, support_level, warnings, size_bytes,
        node_count."""

    def convert(self, path: str) -> tuple[dict[str, Any], int]:
        """(model IR 1.1, file size)."""

    def read_tensor_slice(
        self, path: str, name: str, starts: list[int], lengths: list[int]
    ) -> dict[str, Any]:
        """dtype, shape, values (a list), exact, note. See tensors.py."""

    def tensor_stats(self, path: str, name: str) -> dict[str, Any]:
        """See tensors.accumulate_stats."""


class InferenceAdapter(Protocol):
    """Optional part of an adapter that can run models (supports_inference)."""

    def describe_model(self, path: str) -> dict[str, Any]: ...

    def run_inference(
        self,
        path: str,
        mode: str,
        options: dict[str, Any],
        image: bytes,
        provider: str,
    ) -> dict[str, Any]: ...

    def stream_camera(
        self,
        path: str,
        camera_index: int,
        options: dict[str, Any],
        provider: str,
        max_fps: float,
        is_active: Any,
    ) -> Iterator[dict[str, Any]]: ...
