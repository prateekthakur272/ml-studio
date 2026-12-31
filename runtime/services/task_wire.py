"""The task contract's messages (`contracts/.../tasks.proto`) to and from what the tasks work with.

A task is configured with a plain dict and reports events as (type, time, JSON). This is the
only place that knows how those map onto the typed messages, so the rest of the runtime does
not change when the contract does.
"""

import json
import re

from google.protobuf.json_format import MessageToDict
from mlstudio.runtime.v1 import tasks_pb2 as pb

from adapters.onnx_runtime.common import parse_options
from services import conversion, evaluation_run, pickle_loader, training
from services.tasks import SELF_TEST

# Which message of `TaskSpec` runs which task.
TASK_OF_FIELD = {
    "self_test": SELF_TEST,
    "train": training.TASK_TYPE,
    "evaluate": evaluation_run.TASK_TYPE,
    "convert_model": conversion.TASK_TYPE,
    "convert_weights": conversion.WEIGHTS_TASK_TYPE,
    "load_model": pickle_loader.TASK_TYPE,
}

_STATE = {
    "running": pb.TASK_STATE_RUNNING,
    "cancelling": pb.TASK_STATE_CANCELLING,
    "completed": pb.TASK_STATE_COMPLETED,
    "failed": pb.TASK_STATE_FAILED,
    "cancelled": pb.TASK_STATE_CANCELLED,
}


_TERMINAL_CODES = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]|[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def plain(text: str) -> str:
    """Text for a person: the colour and cursor codes a program writes for a terminal, and other
    control characters, taken out. Other programs (PyTorch, uv) put them in their messages."""
    return _TERMINAL_CODES.sub("", text)


class WireError(ValueError):
    """The request names no task."""


def task_of(spec: pb.TaskSpec) -> tuple[str, dict]:
    """The task type and its configuration, from a `TaskSpec`."""
    field = spec.WhichOneof("task")
    if field is None:
        raise WireError("the request names no task")
    config = MessageToDict(getattr(spec, field), preserving_proto_field_name=True)
    if field == "evaluate" and "mapping" in config:
        # -1 is a model class the dataset does not have.
        config["mapping"] = [None if m < 0 else m for m in config["mapping"]]
    if field == "evaluate" and config.get("options"):
        config["options"] = parse_options(config["options"])
    return TASK_OF_FIELD[field], config


def event_of(task_id: str, kind: str, stamp: int, payload: bytes) -> pb.TaskEvent | None:
    """One event as the contract says it, or None for a kind the contract does not carry."""
    data = json.loads(payload or b"{}")
    event = pb.TaskEvent(task_id=task_id, timestamp_unix_ms=stamp)
    if kind == "status":
        change = pb.StateChange(
            state=_STATE.get(data.get("status", ""), pb.TASK_STATE_UNSPECIFIED),
            output=data.get("output") or "",
            error=plain(data.get("error") or ""),
        )
        if "best_epoch" in data:
            change.train.CopyFrom(_train_result(data))
        event.state.CopyFrom(change)
    elif kind == "progress":
        event.progress.value = float(data.get("progress", 0.0))
    elif kind == "log":
        event.log.text = plain(str(data.get("text", "")))
    elif kind == "metrics":
        fields = {f.name for f in pb.EpochMetrics.DESCRIPTOR.fields}
        event.metrics.CopyFrom(pb.EpochMetrics(**{k: v for k, v in data.items() if k in fields}))
    else:
        return None
    return event


def _train_result(data: dict) -> pb.TrainResult:
    result = pb.TrainResult(
        best_epoch=int(data.get("best_epoch") or 0),
        best_val_acc=float(data.get("best_val_acc") or 0.0),
        device=data.get("device") or "",
        classes=data.get("classes") or [],
        split_fallback=bool(data.get("split_fallback")),
    )
    return result
