"""The task contract's messages to the dicts the tasks work with, and the events back."""

import json
from pathlib import Path

import pytest
from mlstudio.runtime.v1 import tasks_pb2
from rpc import pb

from services import conversion, evaluation_run, pickle_loader, task_wire, training
from services.tasks import SELF_TEST


def spec(**one):
    return pb.TaskSpec(**one)


def test_every_kind_of_task_in_the_contract_runs_a_task():
    fields = {f.name for f in pb.TaskSpec.DESCRIPTOR.oneofs_by_name["task"].fields}
    assert fields == set(task_wire.TASK_OF_FIELD)


def test_a_training_keeps_only_what_was_given_so_the_runtimes_defaults_still_apply():
    # Absolute on every system ("/p" is not one on Windows).
    p, d, r, o = (str(Path(x).resolve()) for x in ("/p", "/d", "/r", "/o"))
    python = str(Path(p) / ".venv" / "bin" / "python")
    task, config = task_wire.task_of(
        spec(
            train=pb.TrainClassifier(
                project=p,
                dataset=d,
                run_dir=r,
                output_dir=o,
                python=python,
                epochs=3,
                weight_decay=0.0,
                augment=pb.Augmentation(flip=True, shift=4),
            )
        )
    )
    assert task == training.TASK_TYPE
    assert config == {
        "project": p,
        "dataset": d,
        "run_dir": r,
        "output_dir": o,
        "python": python,
        "epochs": 3,
        # Given as zero on purpose: that is a value, not "left out".
        "weight_decay": 0.0,
        "augment": {"flip": True, "shift": 4},
    }
    training.request({**config, "dataset": d, "run_dir": r, "output_dir": o, "project": p})


def test_an_evaluations_missing_classes_are_null_and_a_conversion_keeps_its_consent():
    task, config = task_wire.task_of(
        spec(evaluate=pb.EvaluateModel(model="/m.onnx", mapping=[0, -1, 2], confidence=0.5))
    )
    assert task == evaluation_run.TASK_TYPE
    assert config["mapping"] == [0, None, 2] and config["confidence"] == 0.5
    task, config = task_wire.task_of(
        spec(
            convert_model=pb.ConvertModel(
                source="/m.pt", allow_code_execution=True, input_shape=[1, 3, 8, 8]
            )
        )
    )
    assert task == conversion.TASK_TYPE
    assert config["allow_code_execution"] is True and config["input_shape"] == [1, 3, 8, 8]
    _, config = task_wire.task_of(spec(load_model=pb.LoadModel(source="/m.pt")))
    assert "allow_code_execution" not in config, "no consent given means none is sent"
    assert task_wire.task_of(spec(load_model=pb.LoadModel()))[0] == pickle_loader.TASK_TYPE


def test_weights_carry_their_architecture_and_class_names():
    task, config = task_wire.task_of(
        spec(
            convert_weights=pb.ConvertWeights(
                source="/w.pt", architecture="resnet18", classes=3, class_names=["a", "b", "c"]
            )
        )
    )
    assert task == conversion.WEIGHTS_TASK_TYPE
    assert config["classes"] == 3 and config["class_names"] == ["a", "b", "c"]


def test_a_spec_with_no_task_is_an_error_and_the_self_test_has_its_name():
    with pytest.raises(task_wire.WireError):
        task_wire.task_of(pb.TaskSpec())
    assert task_wire.task_of(spec(self_test=pb.SelfTest(steps=2)))[0] == SELF_TEST


def event(kind, payload):
    return task_wire.event_of("t", kind, 123, json.dumps(payload).encode())


def test_events_come_out_as_the_contracts_messages():
    running = event("status", {"status": "running"})
    assert running.state.state == tasks_pb2.TASK_STATE_RUNNING and running.timestamp_unix_ms == 123
    failed = event("status", {"status": "failed", "error": "No dataset."})
    assert failed.state.state == tasks_pb2.TASK_STATE_FAILED and failed.state.error == "No dataset."
    done = event(
        "status",
        {
            "status": "completed",
            "output": "/o/m.onnx",
            "best_epoch": 4,
            "best_val_acc": 0.91,
            "device": "cpu",
            "classes": ["red", "blue"],
            "split_fallback": False,
        },
    )
    assert done.state.output == "/o/m.onnx"
    assert done.state.train.best_epoch == 4 and list(done.state.train.classes) == ["red", "blue"]
    assert event("progress", {"progress": 0.5}).progress.value == 0.5
    assert event("log", {"text": "hello"}).log.text == "hello"
    metrics = event("metrics", {"epoch": 2, "epochs": 5, "val_acc": 0.8, "extra": "ignored"})
    assert metrics.metrics.epoch == 2 and metrics.metrics.val_acc == 0.8
    assert event("anything else", {}) is None


def test_a_status_with_no_extra_result_has_none():
    done = event("status", {"status": "completed", "output": "/o/x.onnx"})
    assert done.state.WhichOneof("result") is None


def test_what_other_programs_say_loses_its_terminal_codes():
    colourful = "Weights only load failed. \x1b[1mdo those steps only if you trust it\x1b[0m.\x07"
    failed = event("status", {"status": "failed", "error": colourful})
    assert failed.state.error == "Weights only load failed. do those steps only if you trust it."
    assert "\x1b" not in event("log", {"text": "\x1b[32mdone\x1b[0m"}).log.text
    assert (
        task_wire.plain("plain text, with a tab\tand a newline\n")
        == "plain text, with a tab\tand a newline\n"
    )


def test_an_evaluations_preprocessing_reaches_the_task_as_an_object():
    evaluate = tasks_pb2.EvaluateModel(options='{"resize": "letterbox"}')
    _, config = task_wire.task_of(spec(evaluate=evaluate))
    assert config["options"] == {"resize": "letterbox"}
    _, without = task_wire.task_of(spec(evaluate=tasks_pb2.EvaluateModel(model="/m.onnx")))
    assert "options" not in without
