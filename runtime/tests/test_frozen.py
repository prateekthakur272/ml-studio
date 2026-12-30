"""The runtime built as a native executable finds its own parts differently from running source."""

import sys

import pytest

import services
from adapters.llm import session
from adapters.tflite_format import sessions


def test_source_runtime_finds_its_folder_beside_the_code():
    assert not services.frozen()
    assert (services.runtime_root() / "run_service.py").is_file()
    assert (services.runtime_root() / "scripts" / "train.py").is_file()


def test_a_frozen_runtime_is_told_where_its_source_is(monkeypatch, tmp_path):
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setenv("MLSTUDIO_RUNTIME", str(tmp_path))
    assert services.frozen()
    assert services.runtime_root() == tmp_path
    monkeypatch.delenv("MLSTUDIO_RUNTIME")
    with pytest.raises(RuntimeError, match="MLSTUDIO_RUNTIME"):
        services.runtime_root()


def test_the_trial_run_and_the_language_worker_are_copies_of_the_frozen_program(monkeypatch):
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    assert sessions.probe_command("/m.tflite") == [sys.executable, sessions.PROBE_FLAG, "/m.tflite"]
    program, readable = session.command()
    assert program == [sys.executable, "--llm-worker"]
    assert readable and readable[0].is_dir()


def test_from_source_they_are_python_running_the_script():
    command = sessions.probe_command("/m.tflite")
    assert command[:3] == [sys.executable, "-I", "-c"]
    program, _ = session.command()
    assert program[:2] == [sys.executable, "-I"] and program[-1] == "--llm-worker"
