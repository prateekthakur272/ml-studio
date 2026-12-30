"""The parent's side of a model process: start it confined, keep it for the
next message, stop it when another model is wanted or the worker ends."""

import contextlib
import json
import os
import queue
import subprocess
import sys
import tempfile
import threading
from collections.abc import Iterator
from pathlib import Path

from adapters.base.errors import AdapterError
from services.log import log
from services.sandbox import confine

LOAD_TIMEOUT = 600.0
_lock = threading.Lock()
_current: "Child | None" = None


def command() -> tuple[list[str], list[Path]]:
    """How to start the worker, and what it must be able to read to start."""
    if getattr(sys, "frozen", False):
        # The built runtime starts a copy of itself, which `run_service.py` makes the worker.
        return [sys.executable, "--llm-worker"], [Path(sys.executable).resolve().parent]
    script = Path(__file__).resolve().parents[2] / "run_service.py"
    readable = [script.parent, Path(sys.prefix).resolve(), Path(sys.base_prefix).resolve()]
    return [sys.executable, "-I", str(script), "--llm-worker"], readable


class Child:
    def __init__(self, path: str, n_ctx: int, gpu: bool):
        self.key = (path, n_ctx, gpu)
        self.info: dict = {}
        self._busy = threading.Lock()
        self._work = tempfile.TemporaryDirectory(prefix="mlstudio-llm-")
        work = Path(self._work.name).resolve()
        program, readable = command()
        # Metal and the CPU both only read the model; nothing is ever written.
        wrapped, confined = confine(program, work, [*readable, Path(path).resolve()], services=True)
        if not confined:
            log("warning", "INVALID_REQUEST", "no sandbox here: the model runs unconfined")
        env = {
            k: v
            for k, v in os.environ.items()
            if not k.startswith(("PYTHON", "_PYI", "DYLD_", "LD_LIBRARY", "VIRTUAL_ENV"))
        }
        for name in ("HOME", "TMPDIR", "TEMP", "TMP"):
            env[name] = str(work)
        self.process = subprocess.Popen(
            wrapped,
            cwd=work,
            env=env,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
            start_new_session=True,
        )
        self._events: queue.Queue = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()
        self._send({"op": "load", "path": path, "n_ctx": n_ctx, "gpu": gpu})
        loaded = self._next(LOAD_TIMEOUT)
        if loaded.get("event") != "loaded":
            self.close()
            raise AdapterError(
                loaded.get("code", "ARTIFACT_CORRUPT"),
                loaded.get("message", "The model could not be loaded."),
            )
        self.info = loaded["info"]

    def _read(self) -> None:
        for line in self.process.stdout:
            with contextlib.suppress(ValueError):
                self._events.put(json.loads(line))
        self._events.put(None)  # the process ended

    def _send(self, command: dict) -> None:
        try:
            self.process.stdin.write(json.dumps(command) + "\n")
            self.process.stdin.flush()
        except OSError:
            pass  # the process is gone; the next read says so

    def _next(self, timeout: float) -> dict:
        try:
            event = self._events.get(timeout=timeout)
        except queue.Empty:
            self.close()
            raise AdapterError("INTERNAL_ERROR", "The model took too long to answer.") from None
        if event is None:
            self.close()
            raise AdapterError(
                "ARTIFACT_CORRUPT",
                "The model process stopped. The file may be damaged or too big for this computer.",
            )
        return event

    def generate(self, request: dict, stop: threading.Event) -> Iterator[dict]:
        if not self._busy.acquire(blocking=False):
            raise AdapterError("RESOURCE_EXHAUSTED", "The model is answering another message.")
        try:
            self._send({"op": "generate", **request})
            cancelled = False
            while True:
                if stop.is_set() and not cancelled:
                    self._send({"op": "cancel"})
                    cancelled = True
                try:
                    event = self._events.get(timeout=0.2)
                except queue.Empty:
                    continue
                if event is None:
                    self.close()
                    raise AdapterError("INTERNAL_ERROR", "The model process stopped unexpectedly.")
                if event["event"] == "error":
                    raise AdapterError(event["code"], event["message"])
                yield event
                if event["event"] == "done":
                    return
        finally:
            self._busy.release()

    def alive(self) -> bool:
        return self.process.poll() is None

    def close(self) -> None:
        if self.process.poll() is None:
            self.process.kill()
        with contextlib.suppress(Exception):
            self.process.wait(timeout=5)
        self._work.cleanup()


@contextlib.contextmanager
def acquire(path: str, n_ctx: int, gpu: bool):
    """The process for this model, started if need be. One model is kept."""
    global _current
    key = (path, n_ctx, gpu)
    with _lock:
        if _current is None or _current.key != key or not _current.alive():
            if _current is not None:
                _current.close()
            _current = None
            _current = Child(path, n_ctx, gpu)
        child = _current
    yield child


def close_all() -> None:
    global _current
    with _lock:
        if _current is not None:
            _current.close()
            _current = None
