"""Worker entry point. Launched as `python -I run_worker.py`, so add our own path."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from worker.server import main  # noqa: E402

sys.exit(main())
