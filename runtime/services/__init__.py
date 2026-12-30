"""ML Studio runtime services (contracts in ../contracts)."""

import os
import sys
from pathlib import Path

__version__ = "0.2.0"
PROTOCOL_VERSION = 2


def frozen() -> bool:
    """Whether this is the runtime built as a native executable (PyInstaller)."""
    return bool(getattr(sys, "frozen", False))


def runtime_root() -> Path:
    """The runtime's source folder (`adapters/`, `scripts/`). A project's own Python runs some of it
    (the training, evaluation and conversion scripts import it), so it is always shipped as plain
    files; the frozen executable is told where by the app (`MLSTUDIO_RUNTIME`)."""
    if frozen():
        given = os.environ.get("MLSTUDIO_RUNTIME")
        if not given:
            raise RuntimeError("The runtime's folder was not given (MLSTUDIO_RUNTIME).")
        return Path(given)
    return Path(__file__).resolve().parents[1]


# protoc emits absolute imports (`mlstudio.runtime.v1`) rooted at this directory.
sys.path.append(str(Path(__file__).resolve().parents[1] / "generated"))
