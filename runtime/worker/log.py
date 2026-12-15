"""Structured JSON logs on stderr. Never log tokens or tensor contents."""

import json
import sys
from datetime import UTC, datetime


def log(severity: str, code: str, message: str, task_id: str | None = None) -> None:
    record = {
        "timestamp": datetime.now(UTC).isoformat(),
        "severity": severity,
        "component": "worker",
        "task_id": task_id,
        "code": code,
        "message": message,
    }
    print(json.dumps(record), file=sys.stderr, flush=True)
