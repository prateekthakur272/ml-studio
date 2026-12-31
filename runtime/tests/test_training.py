"""Training through the task system, on a project's own Python (with torch)."""

import importlib.util
import json
import sys
import threading
import time
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

from adapters.evaluation import evaluate
from adapters.onnx_runtime import detection
from services import conversion, tasks, training


def folder_dataset(root, per_class=24):
    """Two classes a model can tell apart at a glance: red and blue pictures."""
    if root.exists():
        return str(root)
    rng = np.random.default_rng(1)
    for label, channel in (("red", 0), ("blue", 2)):
        (root / label).mkdir(parents=True)
        for number in range(per_class):
            pixels = rng.integers(0, 40, (36, 36, 3)).astype(np.uint8)
            pixels[:, :, channel] += 180
            Image.fromarray(pixels).save(root / label / f"{number}.png")
    return str(root)


def config(tmp_path, project=None, **changes):
    base = {
        "project": str(project or tmp_path / "project"),
        "dataset": folder_dataset(tmp_path / "data"),
        "dataset_options": json.dumps({"split": {"train": 0.7, "val": 0.3, "test": 0, "seed": 3}}),
        "run_dir": str(tmp_path / "runs" / "one"),
        "output_dir": str(tmp_path / "models"),
        "name": "colours",
        "model": "simple_cnn",
        "epochs": 3,
        "batch_size": 8,
        "image_size": 32,
        "lr": 0.003,
        "device": "cpu",
    }
    if project is not None:
        # The app names the project's Python; the runtime does not look for it.
        base["python"] = str(Path(project) / ".venv" / "bin" / "python")
    return {**base, **changes}


def wait(task, seconds=240):
    deadline = time.monotonic() + seconds
    while task.status not in tasks.TERMINAL and time.monotonic() < deadline:
        time.sleep(0.1)
    return task


def events_of(task, kind):
    return [json.loads(payload) for event, _, payload in task.events if event == kind]


@pytest.mark.parametrize(
    ("change", "words"),
    [
        ({"dataset": "relative"}, "absolute"),
        ({"model": "vgg"}, "model"),
        ({"epochs": 0}, "epochs"),
        ({"epochs": True}, "epochs"),
        ({"lr": -1}, "lr"),
        ({"device": "tpu"}, "device"),
        ({"name": "a/b"}, "name"),
        ({"augment": {"rotate": 3}}, "augment"),
        ({"weights": "x.pt"}, "weights"),
        ({"project": "relative"}, "project"),
        ({"python": "python3"}, "python"),
    ],
)
def test_bad_requests_are_refused_before_anything_starts(tmp_path, change, words):
    manager = tasks.TaskManager()
    with pytest.raises(tasks.TaskError, match=words) as error:
        manager.start("t", training.TASK_TYPE, json.dumps(config(tmp_path, **change)).encode())
    assert error.value.reason == "invalid"


def test_a_dataset_for_boxes_cannot_train_a_classifier(tmp_path):
    (tmp_path / "images").mkdir()
    Image.new("RGB", (8, 8)).save(tmp_path / "images" / "a.png")
    (tmp_path / "labels").mkdir()
    (tmp_path / "labels" / "a.txt").write_text("0 0.5 0.5 0.2 0.2\n")
    (tmp_path / "data.yaml").write_text("names: [thing]\ntrain: images\nval: images\n")
    manager = tasks.TaskManager()
    task = manager.start(
        "t", training.TASK_TYPE, json.dumps(config(tmp_path, dataset=str(tmp_path))).encode()
    )
    assert wait(task, 30).status == "failed"
    assert "classification" in json.loads(task.events[-1][2])["error"]


def test_training_reports_metrics_and_yields_a_model_that_scores_well(tmp_path, torch_project):
    manager = tasks.TaskManager()
    task = manager.start(
        "t", training.TASK_TYPE, json.dumps(config(tmp_path, torch_project)).encode()
    )
    assert wait(task).status == "completed", task.events[-1]
    last = json.loads(task.events[-1][2])
    model = last["output"]
    assert model.endswith("colours.onnx") and last["best_val_acc"] >= 0.9
    assert last["split_fallback"] is False and last["classes"] == ["blue", "red"]

    rows = events_of(task, "metrics")
    assert [r["epoch"] for r in rows] == [1, 2, 3]
    assert {"train_loss", "val_loss", "train_acc", "val_acc", "lr"} <= set(rows[0])
    run = tmp_path / "runs" / "one"
    assert len((run / "metrics.jsonl").read_text().splitlines()) == 3
    assert (run / "best.pt").is_file() and (run / "last.pt").is_file()
    assert not (run / "model.onnx").exists()  # moved to the project's models

    # The file works with the rest of the product, with default settings.
    out = tmp_path / "eval.json"
    result = json.loads(
        evaluate(
            {
                "model": model,
                "dataset": str(tmp_path / "data"),
                "output": str(out),
                "split": "val",
                "dataset_options": config(tmp_path, torch_project)["dataset_options"],
            }
        ).read_text()
    )
    assert result["metrics"]["accuracy"] >= 0.9
    assert result["model_classes"] == ["blue", "red"] or result["model_classes"] == ["red", "blue"]


def test_cancelling_keeps_the_checkpoint_and_training_can_resume(tmp_path, torch_project):
    manager = tasks.TaskManager()
    settings = config(tmp_path, torch_project, epochs=40)
    task = manager.start("a", training.TASK_TYPE, json.dumps(settings).encode())
    start = time.monotonic()
    while not events_of(task, "metrics") and time.monotonic() - start < 120:
        time.sleep(0.1)
    assert manager.cancel("a")
    assert wait(task, 30).status == "cancelled"
    run = tmp_path / "runs" / "one"
    assert (run / "last.pt").is_file()

    again = manager.start(
        "b", training.TASK_TYPE, json.dumps({**settings, "epochs": 3, "resume": True}).encode()
    )
    assert wait(again).status == "completed", again.events[-1]
    assert any("Resumed" in e["text"] for e in events_of(again, "log"))


def test_cancel_stops_a_run_that_is_still_preparing(tmp_path, monkeypatch):
    started = threading.Event()

    def slow(*_, **__):
        started.set()
        time.sleep(5)
        raise conversion.ConversionError("not here")

    monkeypatch.setattr(conversion, "project_interpreter", slow)
    manager = tasks.TaskManager()
    task = manager.start("c", training.TASK_TYPE, json.dumps(config(tmp_path)).encode())
    assert started.wait(30)
    manager.cancel("c")
    assert wait(task, 30).status in ("failed", "cancelled")


def test_a_project_without_an_environment_is_told_to_make_one(tmp_path):
    manager = tasks.TaskManager()
    config_ = config(tmp_path, tmp_path / "bare-project")
    task = manager.start("n", training.TASK_TYPE, json.dumps(config_).encode())
    assert wait(task, 60).status == "failed"
    assert "was not found" in json.loads(task.events[-1][2])["error"]


def test_a_project_missing_torch_is_told_which_packages_to_add(tmp_path, monkeypatch):
    monkeypatch.setattr(
        conversion,
        "project_python",
        lambda python=None: Path(sys.executable),  # a Python that has no torch
    )
    manager = tasks.TaskManager()
    task = manager.start("m", training.TASK_TYPE, json.dumps(config(tmp_path)).encode())
    assert wait(task, 60).status == "failed"
    error = json.loads(task.events[-1][2])["error"]
    assert "missing" in error and "torch" in error and "Python packages" in error


def test_the_interpreter_the_app_names_is_used_instead_of_the_projects_managed_folder(tmp_path):
    # No environment in the project folder, but the app names the interpreter the project uses.
    fake = tmp_path / "py" / "python"
    fake.parent.mkdir()
    fake.write_text("")
    assert conversion.project_python(fake) == fake
    program, _ = conversion.project_interpreter(tmp_path, [], python=sys.executable)
    assert program[0] == sys.executable


def test_a_named_interpreter_that_is_missing_or_relative_is_an_error_not_a_fallback(tmp_path):
    managed = tmp_path / ".venv" / "bin"
    managed.mkdir(parents=True)
    (managed / "python").write_text("")
    with pytest.raises(conversion.ConversionError, match="was not found"):
        conversion.project_python(tmp_path / "gone" / "python")
    with pytest.raises(conversion.ConversionError, match="was not found"):
        conversion.project_python("python3")
    # Nothing named is an error: the runtime does not look in the project for an environment.
    with pytest.raises(conversion.ConversionError, match="No Python was given"):
        conversion.project_python(None)


def test_a_picture_that_cannot_be_read_is_left_out_and_named(tmp_path):
    path = Path(__file__).resolve().parents[1] / "scripts" / "train.py"
    spec = importlib.util.spec_from_file_location("train_script", path)
    script = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(script)

    class Tensor:
        def __init__(self, array):
            self.array = array

        def permute(self, *order):
            return self.array.transpose(order)

    class Torch:
        from_numpy = Tensor

    good, broken = tmp_path / "good.png", tmp_path / "broken.jpg"
    Image.new("RGB", (8, 8)).save(good)
    broken.write_bytes(b"not a picture")
    items = [[str(broken), 0], [str(good), 1], [str(tmp_path / "gone.jpg"), 0]]
    for cache in (True, False):
        pictures = script.Pictures(Torch, items, 4, cache)
        assert pictures.items == [[str(good), 1]]
        assert [Path(p).name for p in pictures.skipped] == ["broken.jpg", "gone.jpg"]
        assert pictures.get(0).shape == (3, 4, 4)


def test_a_model_the_app_made_is_not_normalised_a_second_time():
    options = {"resize": "stretch", "normalize": {"preset": "imagenet"}}
    changed = detection.own_normalisation(options)
    assert changed["normalize"] == {"preset": "unit"} and changed["resize"] == "stretch"

    class Session:
        def __init__(self, **metadata):
            self.metadata = metadata

        def get_modelmeta(self):
            return type("Meta", (), {"custom_metadata_map": self.metadata})()

    assert detection.declared(Session(trained_by="ML Studio")).normalises
    assert not detection.declared(Session()).normalises
