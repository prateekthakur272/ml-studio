"""ML Studio runtime services (contracts in ../contracts)."""

import sys
from pathlib import Path

__version__ = "0.2.0"
PROTOCOL_VERSION = 2

# protoc emits absolute imports (`mlstudio.runtime.v1`) rooted at this directory.
sys.path.append(str(Path(__file__).resolve().parents[1] / "generated"))
