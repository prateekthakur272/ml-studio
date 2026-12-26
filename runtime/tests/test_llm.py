"""Chat and generation: request checks, the child-process protocol with a
stand-in worker, and a real model when one is named."""

import json
import os
import sys
import threading

import pytest

from adapters import llm, registry
from adapters.base.errors import AdapterError
from adapters.llm import session

# Speaks the worker's protocol without llama.cpp.
FAKE_WORKER = r"""
import json, os, queue, sys, threading, time
events = os.fdopen(os.dup(1), "w", buffering=1)
commands, cancelled = queue.Queue(), threading.Event()
def send(event): events.write(json.dumps(event) + "\n")
def listen():
    for line in sys.stdin:
        command = json.loads(line)
        if command.get("op") == "cancel": cancelled.set()
        else: commands.put(command)
    commands.put(None)
threading.Thread(target=listen, daemon=True).start()
while (command := commands.get()) is not None:
    if command["op"] == "load":
        if command["path"].endswith("crash.gguf"):
            os._exit(3)
        send({"event": "loaded", "info": {"context": command["n_ctx"]}})
    elif command["op"] == "generate":
        cancelled.clear()
        for number in range(1000):
            if cancelled.is_set():
                send({"event": "done", "stats": {"tokens": number, "finish_reason": "cancelled"}})
                break
            send({"event": "token", "text": f"t{number} "})
            time.sleep(0.01)
            if number == 2 and command["params"]["max_tokens"] == 3:
                send({"event": "done", "stats": {"tokens": 3, "finish_reason": "length"}})
                break
"""


@pytest.fixture
def fake(tmp_path, monkeypatch):
    script = tmp_path / "worker.py"
    script.write_text(FAKE_WORKER)
    monkeypatch.setattr(session, "command", lambda: ([sys.executable, str(script)], []))
    monkeypatch.setattr(session, "confine", lambda command, work, readable, **kw: (command, False))
    monkeypatch.setattr(llm, "available", lambda: True)
    yield
    session.close_all()


def request(**extra):
    return json.dumps({"mode": "chat", "messages": [{"role": "user", "content": "hi"}], **extra})


def test_requests_are_checked_and_given_defaults():
    found = llm.parse_request(request(), 2048)
    assert found["params"]["max_tokens"] == 512 and found["n_ctx"] == 2048
    assert llm.parse_request(request(n_ctx=512), 2048)["n_ctx"] == 512
    for bad in (
        '{"mode": "chat", "messages": []}',
        '{"mode": "chat", "messages": [{"role": "assistant", "content": "x"}]}',
        '{"mode": "other"}',
        request(temperature=5),
        request(max_tokens=0),
        request(n_ctx=999999),
        request(stop=["a"] * 5),
        request(seed=-1),
        "not json",
    ):
        with pytest.raises(AdapterError):
            llm.parse_request(bad, 2048)


def test_tokens_stream_and_the_process_is_kept(fake, tmp_path):
    path = str(tmp_path / "m.gguf")
    first = list(llm.generate(path, request(max_tokens=3), 2048, threading.Event()))
    assert [e.get("text") for e in first[:3]] == ["t0 ", "t1 ", "t2 "]
    assert first[-1]["stats"]["finish_reason"] == "length"
    process = session._current.process
    list(llm.generate(path, request(max_tokens=3), 2048, threading.Event()))
    assert session._current.process is process
    # Another model replaces it.
    list(llm.generate(str(tmp_path / "n.gguf"), request(max_tokens=3), 2048, threading.Event()))
    assert process.poll() is not None


def test_cancelling_ends_the_answer(fake, tmp_path):
    stop = threading.Event()
    threading.Timer(0.2, stop.set).start()
    events = list(llm.generate(str(tmp_path / "m.gguf"), request(), 2048, stop))
    assert events[-1]["stats"]["finish_reason"] == "cancelled"


def test_a_model_that_kills_its_process_is_reported(fake, tmp_path):
    with pytest.raises(AdapterError, match="stopped"):
        list(llm.generate(str(tmp_path / "crash.gguf"), request(), 2048, threading.Event()))
    # The next request starts a fresh process.
    ok = list(
        llm.generate(str(tmp_path / "m.gguf"), request(max_tokens=3), 2048, threading.Event())
    )
    assert ok[-1]["event"] == "done"


@pytest.mark.skipif(not os.environ.get("ML_STUDIO_TEST_GGUF"), reason="no model file named")
def test_a_real_model_answers_in_its_sandbox():
    path = os.environ["ML_STUDIO_TEST_GGUF"]
    adapter = registry.runner_for(path)
    assert adapter.describe_model(path)["suggested_mode"] == "chat"
    body = json.dumps({"mode": "completion", "prompt": "Once", "max_tokens": 8, "temperature": 0})
    events = list(adapter.generate(path, body, threading.Event()))
    assert events[-1]["stats"]["tokens"] == 8
    session.close_all()
