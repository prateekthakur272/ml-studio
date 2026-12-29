import json
import os
import subprocess
import sys
from pathlib import Path

import grpc
import pytest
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
        task_id=task_id,
        task_type="diagnostics.self_test",
        configuration_json=json.dumps(config).encode(),
    )
    return stub.StartTask(request, metadata=AUTH, timeout=5)


def statuses(stub, task_id="a"):
    request = pb.StreamTaskEventsRequest(task_id=task_id)
    events = stub.StreamTaskEvents(request, metadata=AUTH, timeout=10)
    return [json.loads(e.payload_json)["status"] for e in events if e.event_type == "status"]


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


@pytest.mark.parametrize("config", [{"steps": 0}, {"steps": "3"}, {"step_seconds": 60}])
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


def test_every_service_belongs_to_a_role_and_the_manifest_lists_each_role():
    import tomllib

    from services.server import ROLES

    manifest = tomllib.loads((Path(__file__).parents[1] / "services.toml").read_text())
    roles = set()
    for service in manifest["services"].values():
        # The app-wide and the on-a-project command start the same role.
        found = {
            command[command.index("--role") + 1]
            for command in (service.get("command"), service.get("project_command"))
            if command
        }
        assert len(found) == 1, found
        roles |= found
    assert roles == set(ROLES) - {"all"}
    interfaces = [i for service in manifest["services"].values() for i in service["interfaces"]]
    assert len(interfaces) == len(set(interfaces)) == 7
