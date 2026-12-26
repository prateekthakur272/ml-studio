"""Chat and text generation for GGUF models, by llama.cpp in a child process."""

import json
import threading
from collections.abc import Iterator
from importlib.util import find_spec
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.llm import session

MAX_CHARS = 400_000
ROLES = ("system", "user", "assistant")
DEFAULT_CONTEXT = 4096


def available() -> bool:
    return find_spec("llama_cpp") is not None


def invalid(message: str) -> AdapterError:
    return AdapterError("INVALID_REQUEST", message)


def _number(source: dict, key: str, default, low, high, kind=float):
    value = source.get(key, default)
    ok = type(value) in ((int, float) if kind is float else (int,)) and low <= value <= high
    if not ok:
        raise invalid(f"'{key}' must be a number from {low} to {high}.")
    return kind(value)


def parse_request(text: str, trained_context: int | None) -> dict:
    """The checked request, with defaults filled in."""
    try:
        request = json.loads(text)
    except ValueError as error:
        raise invalid("The request is not valid JSON.") from error
    if not isinstance(request, dict):
        raise invalid("The request must be an object.")
    mode = request.get("mode", "chat")
    if mode not in ("chat", "completion"):
        raise invalid("'mode' must be chat or completion.")
    found: dict = {"mode": mode}
    if mode == "chat":
        messages = request.get("messages")
        valid = isinstance(messages, list) and messages
        valid = valid and all(
            isinstance(m, dict) and m.get("role") in ROLES and isinstance(m.get("content"), str)
            for m in messages
        )
        if not valid or messages[-1]["role"] != "user":
            raise invalid("'messages' must be a list that ends with a user message.")
        size = sum(len(m["content"]) for m in messages)
        found["messages"] = [{"role": m["role"], "content": m["content"]} for m in messages]
    else:
        prompt = request.get("prompt")
        if not isinstance(prompt, str) or not prompt:
            raise invalid("'prompt' must be a non-empty string.")
        size = len(prompt)
        found["prompt"] = prompt
    if size > MAX_CHARS:
        raise invalid("The text is too long.")
    seed = request.get("seed")
    if seed is not None and (type(seed) is not int or not 0 <= seed < 2**31):
        raise invalid("'seed' must be a whole number from 0 to 2147483647.")
    stop = request.get("stop") or []
    if not (isinstance(stop, list) and len(stop) <= 4 and all(isinstance(s, str) for s in stop)):
        raise invalid("'stop' must be a list of up to 4 strings.")
    ceiling = min(32768, trained_context or 32768)
    found["params"] = {
        "max_tokens": _number(request, "max_tokens", 512, 1, 8192, int),
        "temperature": _number(request, "temperature", 0.7, 0, 2),
        "top_p": _number(request, "top_p", 0.95, 0, 1),
        "top_k": _number(request, "top_k", 40, 0, 1000, int),
        "seed": seed,
        "stop": stop,
    }
    found["n_ctx"] = _number(request, "n_ctx", min(DEFAULT_CONTEXT, ceiling), 256, ceiling, int)
    found["gpu"] = request.get("gpu", True) is True
    return found


def describe(path: str, header: dict) -> dict:
    """The playground signature of a model, from its header; nothing is loaded."""
    file = Path(path)
    return {
        "schema_version": "1.0",
        "model": {"name": file.stem, "path": str(file), "size_bytes": file.stat().st_size},
        "inputs": [],
        "outputs": [],
        "providers": [],
        "suggested_mode": "chat",
        "image": None,
        "text": None,
        "labels": None,
        "capabilities": {
            "image": False,
            "text": False,
            "camera": False,
            "tensors": False,
            "chat": available(),
        },
        "llm": header,
        "class_names": None,
        "warnings": [] if available() else ["llama.cpp (llama-cpp-python) is not installed."],
    }


def generate(
    path: str, request_text: str, trained_context: int | None, stop: threading.Event
) -> Iterator[dict]:
    """Events `{"event": "token", "text"}` then `{"event": "done", "stats"}`."""
    if not available():
        raise AdapterError(
            "DEPENDENCY_MISSING", "llama.cpp (llama-cpp-python) is not installed in the worker."
        )
    request = parse_request(request_text, trained_context)
    with session.acquire(path, request["n_ctx"], request["gpu"]) as child:
        yield from child.generate(request, stop)


def shutdown() -> None:
    session.close_all()
