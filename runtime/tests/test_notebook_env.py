"""Environment creation, with a stand-in for uv so nothing is downloaded."""

import json
import os
import stat
import sys
import time

import pytest

from services import conversion, notebook_env, tasks


@pytest.fixture
def fake_uv(tmp_path, monkeypatch):
    """Acts like `uv venv` and `uv pip install`, and records what it was asked."""
    log_file = tmp_path / "uv.log"
    body = tmp_path / "uv_body.py"
    body.write_text(
        f"""import json, os, sys
args = sys.argv[1:]
open({str(log_file)!r}, "a").write(json.dumps(args) + "\\n")
if args[0] == "venv":
    folder = args[-1]
    os.makedirs(folder + "/bin", exist_ok=True)
    os.symlink(sys.executable, folder + "/bin/python")
print("done", args[0])
"""
    )
    # A shell wrapper: a shebang cannot hold a path with a space in it.
    script = tmp_path / "uv"
    script.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{body}" "$@"\n')
    script.chmod(script.stat().st_mode | stat.S_IEXEC)
    monkeypatch.setattr(conversion, "find_uv", lambda: str(script))
    return log_file


def wait(task):
    deadline = time.monotonic() + 30
    while task.status not in tasks.TERMINAL and time.monotonic() < deadline:
        time.sleep(0.05)
    return task


def calls(log_file):
    return [json.loads(line) for line in log_file.read_text().splitlines()]


def test_an_environment_is_made_and_its_python_reported(tmp_path, fake_uv):
    folder = tmp_path / "env"
    manager = tasks.TaskManager()
    task = manager.start(
        "e",
        notebook_env.TASK_TYPE,
        json.dumps({"dir": str(folder), "packages": ["torch"]}).encode(),
    )
    assert wait(task).status == "completed", task.events[-1]
    assert json.loads(task.events[-1][2])["output"] == str(folder / "bin" / "python")
    made, installed = calls(fake_uv)
    assert made[:3] == ["venv", "--python", "3.12"]
    assert installed[:2] == ["pip", "install"]
    assert {"ipykernel", "numpy", "torch"} <= set(installed)


def test_an_existing_environment_is_reused(tmp_path, fake_uv):
    manager = tasks.TaskManager()
    config = json.dumps({"dir": str(tmp_path / "env")}).encode()
    wait(manager.start("a", notebook_env.TASK_TYPE, config))
    wait(manager.start("b", notebook_env.TASK_TYPE, config))
    assert [c[0] for c in calls(fake_uv)] == ["venv", "pip", "pip"]


@pytest.mark.parametrize(
    "config",
    [
        {"dir": "relative"},
        {"dir": "/tmp/x", "packages": ["requests"]},
        {"dir": "/tmp/x", "packages": "torch"},
        {},
    ],
)
def test_bad_requests_are_refused(config):
    with pytest.raises(tasks.TaskError):
        tasks.TaskManager().start("x", notebook_env.TASK_TYPE, json.dumps(config).encode())


def test_without_uv_the_reason_is_given(tmp_path, monkeypatch):
    monkeypatch.setattr(conversion, "find_uv", lambda: None)
    task = tasks.TaskManager().start(
        "n", notebook_env.TASK_TYPE, json.dumps({"dir": str(tmp_path / "env")}).encode()
    )
    assert wait(task).status == "failed"
    assert "uv" in json.loads(task.events[-1][2])["error"]
    assert os.path.isdir(tmp_path)
