"""Conversion of pickled models. The exporter is replaced by a stand-in, so no
test runs code from a model file."""

import json
import sys
import threading
import time
import zipfile
from pathlib import Path

import pytest

from services import conversion
from services.tasks import TaskError, TaskManager

# GLOBAL, EMPTY_TUPLE, NEWOBJ: enough for the static reader to see what it names.
_MODEL = b"\x80\x02ctorch.nn.modules.linear\nLinear\n)\x81."
_OTHER = b"\x80\x02cos\nsystem\n)\x81."
_WRITES_ONNX = "open('model.onnx', 'wb').write(b'onnx')"


def checkpoint(path, data=_MODEL):
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("archive/data.pkl", data)
    return path


def stand_in(monkeypatch, script):
    command = [sys.executable, "-c", script]
    monkeypatch.setattr(
        conversion, "project_interpreter", lambda *a, **k: (command, [Path(sys.base_prefix)])
    )
    # The sandbox has its own tests; the stand-in needs the test environment.
    monkeypatch.setattr(conversion, "confine", lambda command, work, readable: (command, True))


def test_converts_without_touching_the_source_or_existing_files(tmp_path, monkeypatch):
    stand_in(monkeypatch, _WRITES_ONNX)
    source = checkpoint(tmp_path / "yolo.pt")
    before = source.read_bytes()
    out = tmp_path / "artifacts"

    first = conversion.convert(source, out, threading.Event())
    second = conversion.convert(source, out, threading.Event())

    assert [first.name, second.name] == ["yolo.onnx", "yolo-1.onnx"]
    assert first.read_bytes() == b"onnx"
    assert source.read_bytes() == before
    assert sorted(p.name for p in tmp_path.iterdir()) == ["artifacts", "yolo.pt"]


def test_refuses_what_it_cannot_convert(tmp_path, monkeypatch):
    stand_in(monkeypatch, "raise SystemExit('must not run')")
    other = checkpoint(tmp_path / "other.pt", _OTHER)
    with pytest.raises(conversion.ConversionError, match="not a model that can be converted"):
        conversion.convert(other, tmp_path, threading.Event())


def test_passes_the_input_shape_only_when_given(tmp_path, monkeypatch):
    stand_in(monkeypatch, "import sys; open('model.onnx', 'w').write(' '.join(sys.argv[1:]))")
    source = checkpoint(tmp_path / "net.pt")
    without = conversion.convert(source, tmp_path, threading.Event())
    given = conversion.convert(source, tmp_path, threading.Event(), [1, 4])
    assert without.read_text() == "--input model.pt"
    assert given.read_text() == "--input model.pt --shape 1,4"


def test_a_link_left_as_the_result_is_refused(tmp_path, monkeypatch):
    stand_in(monkeypatch, f"import os; os.symlink({str(tmp_path / 'y.pt')!r}, 'model.onnx')")
    with pytest.raises(conversion.ConversionError, match="failed"):
        conversion.convert(checkpoint(tmp_path / "y.pt"), tmp_path / "out", threading.Event())


def test_reports_a_failed_export_and_a_missing_uv(tmp_path, monkeypatch):
    source = checkpoint(tmp_path / "yolo.pt")
    stand_in(monkeypatch, "raise SystemExit('export broke')")
    with pytest.raises(conversion.ConversionError, match="export broke"):
        conversion.convert(source, tmp_path, threading.Event())
    monkeypatch.undo()
    # A project with no environment of its own cannot run it.
    with pytest.raises(conversion.ConversionError, match="No Python was given"):
        conversion.convert(source, tmp_path, threading.Event(), None, tmp_path / "project")


def test_cancelling_stops_the_child(tmp_path, monkeypatch):
    stand_in(monkeypatch, "import time; time.sleep(60)")
    cancelled = threading.Event()
    threading.Timer(0.5, cancelled.set).start()
    started = time.monotonic()
    assert conversion.convert(checkpoint(tmp_path / "y.pt"), tmp_path, cancelled) is None
    assert time.monotonic() - started < 10


def test_the_task_needs_consent_and_reports_the_new_file(tmp_path, monkeypatch):
    stand_in(monkeypatch, _WRITES_ONNX)
    config = {
        "source": str(checkpoint(tmp_path / "y.pt")),
        "output_dir": str(tmp_path),
        "project": str(tmp_path / "project"),
    }
    tasks = TaskManager()
    with pytest.raises(TaskError, match="allow_code_execution"):
        tasks.start("a", conversion.TASK_TYPE, json.dumps(config).encode())

    config["allow_code_execution"] = True
    tasks.start("b", conversion.TASK_TYPE, json.dumps(config).encode())
    last = [json.loads(payload) for _, _, payload in tasks.events("b", lambda: True)][-1]
    assert last == {"status": "completed", "output": str(tmp_path / "y.onnx")}


posix_interpreter = pytest.mark.skipif(
    sys.platform == "win32", reason="the stand-in project interpreter is a shell script"
)


def _environment_with(tmp_path, modules):
    """A project whose interpreter is this test's, with only these modules importable."""
    folder = tmp_path / "project" / ".venv" / "bin"
    folder.mkdir(parents=True)
    wrapper = folder / "python"
    wrapper.write_text(f'#!/bin/sh\nexec "{sys.executable}" "$@"\n')
    wrapper.chmod(0o755)
    return tmp_path / "project"


@posix_interpreter
def test_a_project_without_the_libraries_is_told_which(tmp_path):
    project = _environment_with(tmp_path, [])
    with pytest.raises(conversion.ConversionError) as error:
        conversion.project_interpreter(
            project,
            ["definitely_not_a_module", "sklearn"],
            python=project / ".venv" / "bin" / "python",
        )
    message = str(error.value)
    assert "definitely_not_a_module" in message and "scikit-learn" in message
    assert "Python packages" in message


@posix_interpreter
def test_the_scripts_run_on_the_projects_interpreter(tmp_path):
    project = _environment_with(tmp_path, [])
    program, readable = conversion.project_interpreter(
        project, ["json"], python=project / ".venv" / "bin" / "python"
    )
    assert program[0] == str(project / ".venv/bin/python")
    assert program[1:3] == ["-I", "-B"] and program[3].endswith("scripts/export.py")
    assert conversion.scripts_dir().resolve() in readable
    assert Path(program[3]).is_file()


def test_code_from_a_file_never_runs_without_a_sandbox(tmp_path, monkeypatch):
    stand_in(monkeypatch, "raise SystemExit('must not run')")
    monkeypatch.setattr(conversion, "confine", lambda command, work, readable: (command, False))
    source = checkpoint(tmp_path / "net.pt")
    with pytest.raises(conversion.ConversionError, match="no sandbox"):
        conversion.convert(source, tmp_path, threading.Event())
