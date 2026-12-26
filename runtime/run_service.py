"""Runtime entry point. Launched as `python -I run_service.py`, so add our own path."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from adapters.tflite_format.sessions import PROBE_FLAG, PROBE_SCRIPT  # noqa: E402

if sys.argv[1:2] == ["--llm-worker"]:
    from adapters.llm.worker import main as llm_worker

    sys.exit(llm_worker())

if sys.argv[1:2] == [PROBE_FLAG]:
    # A built runtime runs the trial in a copy of itself (sessions.probe).
    sys.argv = ["-c", *sys.argv[2:]]
    exec(PROBE_SCRIPT)
    sys.exit(0)

from services.server import main  # noqa: E402

sys.exit(main())
