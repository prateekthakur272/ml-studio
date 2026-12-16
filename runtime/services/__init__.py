"""ML Studio Python worker."""

import sys
from pathlib import Path

__version__ = "0.1.0"
PROTOCOL_VERSION = 1

# protoc emits absolute imports (`mlstudio.runtime.v1`) rooted at this directory.
sys.path.append(str(Path(__file__).resolve().parent / "generated"))
