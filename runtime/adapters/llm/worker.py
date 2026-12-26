"""The process that holds one GGUF model and generates from it.

Started by session.py, in a sandbox, so a damaged or hostile model file can
crash or confuse only this process. It speaks JSON lines: commands on stdin,
events on stdout (the real stdout, kept apart from anything llama.cpp prints).
"""

import json
import os
import queue
import sys
import threading
import time


def main() -> int:
    events = os.fdopen(os.dup(1), "w", buffering=1, encoding="utf-8")
    os.dup2(2, 1)  # anything printed by libraries goes to stderr
    commands: queue.Queue = queue.Queue()
    cancelled = threading.Event()

    def send(event: dict) -> None:
        events.write(json.dumps(event) + "\n")
        events.flush()

    def read_commands() -> None:
        for line in sys.stdin:
            try:
                command = json.loads(line)
            except ValueError:
                continue
            if command.get("op") == "cancel":
                cancelled.set()
            else:
                commands.put(command)
        commands.put(None)  # the parent is gone

    threading.Thread(target=read_commands, daemon=True).start()
    model = None
    while (command := commands.get()) is not None:
        try:
            if command["op"] == "load":
                model = _load(command, send)
            elif command["op"] == "generate" and model is not None:
                cancelled.clear()
                _generate(model, command, send, cancelled)
        except Exception as error:
            send({"event": "error", "code": "INTERNAL_ERROR", "message": f"{type(error).__name__}"})
    return 0


def _load(command: dict, send):
    from llama_cpp import Llama

    try:
        model = Llama(
            model_path=command["path"],
            n_ctx=command["n_ctx"],
            n_gpu_layers=-1 if command.get("gpu") else 0,
            use_mmap=True,
            verbose=False,
        )
    except Exception as error:
        send(
            {
                "event": "error",
                "code": "ARTIFACT_CORRUPT",
                "message": f"llama.cpp could not load this model ({type(error).__name__}).",
            }
        )
        return None
    meta = model.metadata
    send(
        {
            "event": "loaded",
            "info": {
                "context": model.n_ctx(),
                "trained_context": int(
                    meta.get(f"{meta.get('general.architecture')}.context_length", 0)
                ),
                "vocab_size": model.n_vocab(),
                "has_chat_template": "tokenizer.chat_template" in meta,
            },
        }
    )
    return model


def _generate(model, command: dict, send, cancelled: threading.Event) -> None:
    params = command["params"]
    options = {
        "max_tokens": params["max_tokens"],
        "temperature": params["temperature"],
        "top_p": params["top_p"],
        "top_k": params["top_k"],
        "stop": params["stop"] or None,
        "stream": True,
    }
    if params.get("seed") is not None:
        options["seed"] = params["seed"]
    if command["mode"] == "chat":
        stream = model.create_chat_completion(messages=command["messages"], **options)
    else:
        stream = model.create_completion(prompt=command["prompt"], **options)
    started = time.perf_counter()
    first = None
    count = 0
    reason = "stop"
    for chunk in stream:
        choice = chunk["choices"][0]
        text = (
            choice.get("delta", {}).get("content")
            if command["mode"] == "chat"
            else choice.get("text")
        )
        if text:
            if first is None:
                first = time.perf_counter()
            count += 1
            send({"event": "token", "text": text})
        if choice.get("finish_reason"):
            reason = choice["finish_reason"]
        if cancelled.is_set():
            reason = "cancelled"
            break
    ended = time.perf_counter()
    stats = {
        "tokens": count,
        "finish_reason": reason,
        "total_ms": round((ended - started) * 1000, 1),
        "first_token_ms": round((first - started) * 1000, 1) if first else None,
        "tokens_per_second": round((count - 1) / (ended - first), 2)
        if first and count > 1 and ended > first
        else None,
        "context_used": model.n_tokens,
    }
    send({"event": "done", "stats": stats})
