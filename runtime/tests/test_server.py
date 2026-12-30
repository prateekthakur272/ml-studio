import json
import os
import subprocess
import sys
from pathlib import Path

import grpc
import pytest
from mlstudio.runtime.v1 import tasks_pb2
from rpc import pb, pb_grpc

from adapters import llm
from adapters.base.format import FORMAT_IDS
from services.common import TOKEN_HEADER
from services.server import create_server

TOKEN = "t" * 40
AUTH = ((TOKEN_HEADER, TOKEN),)


@pytest.fixture
def stub():
    server, tasks, port = create_server("127.0.0.1:0", TOKEN)
    server.start()
    with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
        yield pb_grpc.RuntimeServiceStub(channel)
    tasks.cancel_all()
    server.stop(grace=None)


def start(stub, task_id="a", **config):
    request = pb.StartTaskRequest(
        task_id=task_id, spec=pb.TaskSpec(self_test=pb.SelfTest(**config))
    )
    return stub.StartTask(request, metadata=AUTH, timeout=5)


def statuses(stub, task_id="a"):
    request = pb.StreamTaskEventsRequest(task_id=task_id)
    events = stub.StreamTaskEvents(request, metadata=AUTH, timeout=10)
    return [
        tasks_pb2.TaskState.Name(e.state.state).removeprefix("TASK_STATE_").lower()
        for e in events
        if e.WhichOneof("event") == "state"
    ]


def test_health_and_capabilities(stub):
    health = stub.GetHealth(pb.HealthRequest(), metadata=AUTH, timeout=5)
    assert health.ready and health.protocol_version == 2
    capabilities = stub.GetCapabilities(pb.CapabilitiesRequest(), metadata=AUTH, timeout=5)
    formats = list(capabilities.supported_formats)
    assert formats == sorted(formats)
    assert {"onnx", "safetensors", "gguf", "numpy"} <= set(formats) <= set(FORMAT_IDS)
    described = {f.id: f for f in capabilities.formats}
    assert set(described) == set(formats)
    assert described["onnx"].can_run and described["onnx"].artifact_kind == "complete"
    # Weights only as a file, but a language model can be chatted with.
    assert described["gguf"].artifact_kind == "weights_only"
    assert described["gguf"].can_run == llm.available()
    assert list(described["pytorch"].extensions) == [".pt", ".pth", ".bin"]
    operations = list(capabilities.supported_operations)
    assert operations[0] == "diagnostics.self_test"
    assert set(operations) <= {
        "diagnostics.self_test",
        "inference.run",
        "inference.image",
        "inference.text",
        "inference.camera",
        "inference.llm",
    }


@pytest.mark.parametrize("metadata", [(), ((TOKEN_HEADER, "wrong"),)])
def test_rejects_bad_token(stub, metadata):
    with pytest.raises(grpc.RpcError) as unary:
        stub.GetHealth(pb.HealthRequest(), metadata=metadata, timeout=5)
    assert unary.value.code() == grpc.StatusCode.UNAUTHENTICATED
    with pytest.raises(grpc.RpcError) as stream:
        list(stub.StreamTaskEvents(pb.StreamTaskEventsRequest(), metadata=metadata, timeout=5))
    assert stream.value.code() == grpc.StatusCode.UNAUTHENTICATED


def test_task_completes(stub):
    start(stub, steps=3, step_seconds=0)
    assert statuses(stub) == ["running", "completed"]


def test_progress_arrives_as_typed_events(stub):
    start(stub, steps=4, step_seconds=0)
    request = pb.StreamTaskEventsRequest(task_id="a")
    events = list(stub.StreamTaskEvents(request, metadata=AUTH, timeout=10))
    progress = [e.progress.value for e in events if e.WhichOneof("event") == "progress"]
    assert progress == [0.25, 0.5, 0.75, 1.0]
    assert all(e.timestamp_unix_ms > 0 and e.task_id == "a" for e in events)


def test_a_request_that_names_no_task_is_refused(stub):
    with pytest.raises(grpc.RpcError) as error:
        stub.StartTask(pb.StartTaskRequest(task_id="b"), metadata=AUTH, timeout=5)
    assert error.value.code() == grpc.StatusCode.INVALID_ARGUMENT


def test_cancel_is_idempotent(stub):
    start(stub, steps=100, step_seconds=1)
    cancel = pb.CancelTaskRequest(task_id="a")
    assert stub.CancelTask(cancel, metadata=AUTH, timeout=5).accepted
    assert stub.CancelTask(cancel, metadata=AUTH, timeout=5).accepted
    assert statuses(stub) == ["running", "cancelling", "cancelled"]
    assert stub.CancelTask(cancel, metadata=AUTH, timeout=5).accepted


def test_unknown_task_cancel_is_not_accepted(stub):
    request = pb.CancelTaskRequest(task_id="nope")
    assert not stub.CancelTask(request, metadata=AUTH, timeout=5).accepted


@pytest.mark.parametrize("config", [{"steps": 0}, {"steps": 5000}, {"step_seconds": 60}])
def test_rejects_invalid_configuration(stub, config):
    with pytest.raises(grpc.RpcError) as error:
        start(stub, **config)
    assert error.value.code() == grpc.StatusCode.INVALID_ARGUMENT


def test_worker_exits_when_stdin_closes():
    script = Path(__file__).resolve().parents[1] / "run_service.py"
    process = subprocess.Popen(
        [sys.executable, "-I", "-u", str(script), "--tcp"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env={**os.environ, "MLSTUDIO_TOKEN": TOKEN},
    )
    try:
        assert json.loads(process.stdout.readline())["event"] == "ready"
        _, errors = process.communicate(timeout=10)
        assert process.returncode == 0
        assert TOKEN.encode() not in errors
    finally:
        process.kill()


def test_a_role_hosts_only_its_own_services():
    from mlstudio.runtime.v1 import tasks_pb2, tasks_pb2_grpc

    server, tasks, port = create_server("127.0.0.1:0", TOKEN, role="manager")
    server.start()
    try:
        with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
            health = pb_grpc.RuntimeServiceStub(channel).GetHealth(
                pb.HealthRequest(), metadata=AUTH, timeout=5
            )
            assert health.ready
            with pytest.raises(grpc.RpcError) as refused:
                tasks_pb2_grpc.TaskServiceStub(channel).CancelTask(
                    tasks_pb2.CancelTaskRequest(task_id="x"), metadata=AUTH, timeout=5
                )
            assert refused.value.code() == grpc.StatusCode.UNIMPLEMENTED
    finally:
        server.stop(grace=None)
