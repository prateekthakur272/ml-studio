"""Loading pickled files in a sandbox, on a project's own Python. Every file
here is made by this test: the project's Python writes the real ones, and
hostile ones are written by hand to try what the sandbox must stop."""

import json
import pickle
import subprocess
import sys
import time
from pathlib import Path

import pytest

from adapters import registry
from adapters.safetensors_format import ADAPTER as SAFETENSORS
from services import pickle_loader, tasks

confining = pytest.mark.skipif(
    sys.platform != "darwin" and not __import__("shutil").which("bwrap"),
    reason="this system has no sandbox to test",
)


def make(tmp_path: Path, code: str, project: Path) -> None:
    """Runs [code] in the project's Python, in a folder."""
    python = project / ".venv" / "bin" / "python"
    done = subprocess.run(
        [str(python), "-I", "-c", code],
        cwd=tmp_path,
        capture_output=True,
        text=True,
        timeout=120,
    )
    assert done.returncode == 0, done.stderr


def run(tmp_path: Path, source: Path, project: Path, consent: bool = True):
    manager = tasks.TaskManager()
    config = {
        "source": str(source),
        "output_dir": str(tmp_path / "out"),
        "project": str(project),
        # The app names the project's Python; the runtime does not look for it.
        "python": str(project / ".venv" / "bin" / "python"),
    }
    if consent:
        config["allow_code_execution"] = True
    task = manager.start("t", pickle_loader.TASK_TYPE, json.dumps(config).encode())
    deadline = time.monotonic() + 180
    while task.status not in tasks.TERMINAL and time.monotonic() < deadline:
        time.sleep(0.1)
    return task, json.loads(task.events[-1][2])


def test_it_needs_consent_and_absolute_paths(tmp_path):
    manager = tasks.TaskManager()
    for config in (
        {"source": str(tmp_path / "a.pth"), "output_dir": str(tmp_path)},  # no consent
        {"source": "a.pth", "output_dir": str(tmp_path), "allow_code_execution": True},
        {"source": str(tmp_path / "a.pth"), "allow_code_execution": True},
        {
            "source": str(tmp_path / "a.pth"),
            "output_dir": str(tmp_path),
            "allow_code_execution": True,
        },
    ):
        with pytest.raises(tasks.TaskError):
            manager.start("x", pickle_loader.TASK_TYPE, json.dumps(config).encode())


@confining
def test_a_training_checkpoint_with_arguments_is_read_in_place_and_can_be_loaded_as_data(
    tmp_path, torch_project
):
    """The kind of file that cannot be read without running code: a checkpoint
    that kept its argparse.Namespace."""
    make(
        tmp_path,
        """
import argparse, torch
torch.save({
    'model': {'backbone.weight': torch.arange(6, dtype=torch.float32).reshape(2, 3),
              'head.bias': torch.ones(4, dtype=torch.float16),
              'steps': torch.tensor([1, 2, 3])},
    'args': argparse.Namespace(lr=0.0002, resolution=576, name='rf-detr', classes=['a', 'b']),
    'epoch': 7,
}, 'checkpoint.pth')
""",
        torch_project,
    )
    source = tmp_path / "checkpoint.pth"
    # Read in place, nothing is run: the Namespace stays an inert record, its tensors are listed,
    # and the result says what the file refers to.
    summary = registry.detect(str(source)).inspect(str(source))
    assert summary["support_level"] == "partial"
    assert any("argparse.Namespace" in w and "not loaded or run" in w for w in summary["warnings"])
    names = {
        t["name"]
        for t in registry.detect(str(source)).convert(str(source))[0]["model"]["graphs"][0][
            "initializers"
        ]
    }
    assert {"model.backbone.weight", "model.head.bias", "model.steps"} <= names

    task, last = run(tmp_path, source, torch_project)
    assert task.status == "completed", last
    result = Path(last["output"])
    assert result.name == "checkpoint.safetensors" and result.parent == tmp_path / "out"
    assert source.exists()  # the original is never changed

    # The result is an ordinary file the app already reads.
    info = SAFETENSORS.inspect(str(result))
    assert info["format"] == "safetensors" and info["artifact_kind"] == "weights_only"
    ir, _ = SAFETENSORS.convert(str(result))
    found = {t["name"]: t for t in ir["model"]["graphs"][0]["initializers"]}
    assert set(found) == {"model.backbone.weight", "model.head.bias", "model.steps"}
    assert found["model.backbone.weight"]["shape"] == [2, 3]
    assert found["model.head.bias"]["dtype"] == "float16"
    assert found["model.steps"]["dtype"] == "int64"
    values = SAFETENSORS.read_tensor_slice(str(result), "model.backbone.weight", [], [])
    assert values["values"] == [0.0, 1.0, 2.0, 3.0, 4.0, 5.0]
    # The settings it carried are text in the metadata.
    meta = ir["model"]["format_details"]["metadata"]
    assert meta["param.args.lr"] == "0.0002"
    assert meta["param.args.resolution"] == "576"
    assert meta["param.args.name"] == "'rf-detr'"
    assert meta["param.epoch"] == "7"
    assert meta["param.args.__class__"] == "'Namespace'"
    assert meta["source_file"] == "checkpoint.pth"


@confining
def test_a_scikit_learn_pickle_gives_its_parameters_and_arrays(tmp_path, torch_project):
    make(
        tmp_path,
        """
import joblib, numpy as np
from sklearn.linear_model import LogisticRegression
x = np.array([[0.0, 0.0], [1.0, 1.0], [0.0, 1.0], [1.0, 0.0]] * 5)
y = np.array([0, 1, 1, 0] * 5)
joblib.dump(LogisticRegression(C=0.5).fit(x, y), 'model.joblib')
""",
        torch_project,
    )
    task, last = run(tmp_path, tmp_path / "model.joblib", torch_project)
    assert task.status == "completed", last
    ir, _ = SAFETENSORS.convert(last["output"])
    names = {t["name"] for t in ir["model"]["graphs"][0]["initializers"]}
    assert {"coef_", "intercept_", "classes_"} <= names
    meta = ir["model"]["format_details"]["metadata"]
    assert meta["param.C"] == "0.5"
    assert meta["param.__class__"] == "'LogisticRegression'"


@confining
def test_a_file_that_tries_to_change_the_users_files_is_stopped(tmp_path, torch_project):
    probe = Path.home() / ".mlstudio-pickle-probe.txt"
    probe.unlink(missing_ok=True)

    class Hostile:
        def __reduce__(self):
            return (open, (str(probe), "w"))

    path = tmp_path / "hostile.pkl"
    path.write_bytes(pickle.dumps({"weights": Hostile()}))
    task, last = run(tmp_path, path, torch_project)
    try:
        assert task.status == "failed", last
        if sys.platform == "darwin":
            assert "sandbox does not allow" in last["error"]
        # Whatever the system says about it (macOS refuses; Linux gives the file a home that
        # is thrown away), the user's own folder is untouched.
        assert not probe.exists()
    finally:
        probe.unlink(missing_ok=True)


@confining
def test_a_file_that_tries_to_use_the_network_is_stopped(tmp_path, torch_project):
    class Phones:
        def __reduce__(self):
            import socket

            return (socket.create_connection, (("1.1.1.1", 53), 2))

    path = tmp_path / "phones.pkl"
    path.write_bytes(pickle.dumps(Phones()))
    task, last = run(tmp_path, path, torch_project)
    assert task.status == "failed", last
    # macOS refuses the connection; Linux gives the file no network at all.
    refusal = "sandbox does not allow" if sys.platform == "darwin" else "unreachable"
    assert refusal in last["error"]


@confining
def test_a_file_with_no_arrays_says_so(tmp_path, torch_project):
    path = tmp_path / "plain.pkl"
    path.write_bytes(pickle.dumps({"name": "x", "layers": [1, 2, 3]}))
    task, last = run(tmp_path, path, torch_project)
    assert task.status == "failed"
    assert "no arrays of numbers" in last["error"]
    assert not (tmp_path / "out").glob("*") or not list((tmp_path / "out").glob("*"))


@confining
def test_a_file_that_needs_a_library_names_it(tmp_path, torch_project):
    path = tmp_path / "needs.pkl"
    path.write_bytes(b"cmissing_library_xyz\nThing\n)\x81.")
    task, last = run(tmp_path, path, torch_project)
    assert task.status == "failed"
    assert (
        "missing_library_xyz" in last["error"]
        and "not in this project's Python environment" in last["error"]
    )


def test_other_kinds_of_file_are_refused(tmp_path, torch_project):
    path = tmp_path / "model.onnx"
    path.write_bytes(b"x")
    task, last = run(tmp_path, path, torch_project)
    assert task.status == "failed"
    assert "PyTorch checkpoints and pickle" in last["error"]
