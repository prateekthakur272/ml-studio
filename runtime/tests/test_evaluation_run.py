"""An evaluation runs in a process of its own, on the interpreter it is given."""

import sys
import threading

import pytest
from PIL import Image
from test_evaluation import constant_model

from services import evaluation_run


def config(tmp_path, **extra):
    for label in ("cat", "dog"):
        (tmp_path / "data" / label).mkdir(parents=True)
        Image.new("RGB", (32, 32)).save(tmp_path / "data" / label / "a.png")
    model = constant_model(tmp_path / "m.onnx", [[5.0, 0.0]], ["dog", "cat"])
    return {
        "model": model,
        "dataset": str(tmp_path / "data"),
        "output": str(tmp_path / "run" / "result.json"),
        "project": str(tmp_path),
        "python": sys.executable,
        **extra,
    }


def test_runs_on_the_given_python_and_writes_the_result(tmp_path):
    seen = []
    checked = evaluation_run.request(config(tmp_path))
    output = evaluation_run.run(checked, seen.append, threading.Event())
    assert output.is_file() and seen


def test_says_why_it_failed(tmp_path):
    checked = config(tmp_path, split="nothing")
    with pytest.raises(evaluation_run.EvaluationError, match="no samples"):
        evaluation_run.run(checked, lambda value: None, threading.Event())


def test_a_project_without_an_environment_cannot_evaluate(tmp_path):
    checked = config(tmp_path, python=None)
    with pytest.raises(evaluation_run.EvaluationError, match="No Python was given"):
        evaluation_run.run(checked, lambda value: None, threading.Event())


def test_needs_the_project(tmp_path):
    checked = config(tmp_path)
    del checked["project"]
    with pytest.raises(ValueError, match="project"):
        evaluation_run.request(checked)
