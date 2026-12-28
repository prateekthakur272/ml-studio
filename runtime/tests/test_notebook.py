"""Running cells on a real kernel (the runtime's own Python, which has ipykernel)."""

import json
import sys
import threading
import time

import grpc
import pytest
from mlstudio.runtime.v1 import notebook_pb2 as pb
from mlstudio.runtime.v1 import notebook_pb2_grpc as pb_grpc

from services.common import TOKEN_HEADER
from services.server import create_server

TOKEN = "t" * 40
AUTH = ((TOKEN_HEADER, TOKEN),)


@pytest.fixture
def stub():
    server, tasks, port = create_server("127.0.0.1:0", TOKEN, role="notebook")
    server.start()
    with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
        yield pb_grpc.NotebookServiceStub(channel)
    from services import server as module

    for close in module._closers:
        close()
    server.stop(grace=None)


@pytest.fixture
def notebook(tmp_path):
    return str(tmp_path / "work.ipynb")


def start(stub, path, **fields):
    request = pb.StartKernelRequest(path=path, python=sys.executable, **fields)
    return stub.StartKernel(request, metadata=AUTH, timeout=90)


def run(stub, path, code, timeout=60):
    events = stub.Execute(pb.ExecuteRequest(path=path, code=code), metadata=AUTH, timeout=timeout)
    return [json.loads(e.event_json) for e in events]


def kinds(events):
    return [e["type"] for e in events]


def test_a_cell_prints_and_returns_a_value(stub, notebook):
    info = start(stub, notebook)
    assert info.state == "idle" and info.python == sys.executable and info.python_version
    events = run(stub, notebook, "print('hi')\nimport sys; sys.stderr.write('oops')\n6 * 7")
    assert kinds(events) == ["input", "stream", "stream", "result", "done"]
    assert events[1] == {"type": "stream", "name": "stdout", "text": "hi\n"}
    assert events[2]["name"] == "stderr"
    assert events[3]["data"]["text/plain"] == "42"
    assert events[-1] == {"type": "done", "status": "ok", "execution_count": 1}


def test_variables_persist_between_cells_until_a_restart(stub, notebook):
    start(stub, notebook)
    run(stub, notebook, "x = 10")
    assert run(stub, notebook, "x + 1")[-2]["data"]["text/plain"] == "11"
    stub.Restart(pb.StartKernelRequest(path=notebook), metadata=AUTH, timeout=90)
    after = run(stub, notebook, "x")
    assert after[-2]["type"] == "error" and after[-2]["ename"] == "NameError"
    assert after[-1]["status"] == "error"


def test_an_error_arrives_with_its_traceback(stub, notebook):
    start(stub, notebook)
    events = run(stub, notebook, "1 / 0")
    error = next(e for e in events if e["type"] == "error")
    assert error["ename"] == "ZeroDivisionError" and error["traceback"]


def test_images_arrive_as_data(stub, notebook):
    start(stub, notebook)
    code = (
        "from IPython.display import display, Image\n"
        "import base64\n"
        "png = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8D'\n"
        "'wHwAFAAH/q842iQAAAABJRU5ErkJggg==')\n"
        "display(Image(data=png))"
    )
    shown = next(e for e in run(stub, notebook, code) if e["type"] == "display")
    assert "image/png" in shown["data"]


def test_the_working_folder_and_environment_reach_the_kernel(stub, notebook, tmp_path):
    start(stub, notebook, env_json=json.dumps({"MLSTUDIO_PROJECT": "/the/project"}))
    events = run(
        stub, notebook, "import os\nprint(os.getcwd()); print(os.environ['MLSTUDIO_PROJECT'])"
    )
    text = "".join(e["text"] for e in events if e["type"] == "stream")
    assert str(tmp_path.resolve()) in text and "/the/project" in text


def test_only_mlstudio_variables_may_be_set(stub, notebook):
    with pytest.raises(grpc.RpcError) as refused:
        start(stub, notebook, env_json=json.dumps({"PATH": "/evil"}))
    assert refused.value.code() == grpc.StatusCode.INVALID_ARGUMENT


def test_a_python_without_ipykernel_is_refused_with_advice(stub, notebook, tmp_path):
    fake = tmp_path / "python"
    fake.write_text("#!/bin/sh\nexit 1\n")
    fake.chmod(0o755)
    with pytest.raises(grpc.RpcError) as refused:
        stub.StartKernel(
            pb.StartKernelRequest(path=notebook, python=str(fake)), metadata=AUTH, timeout=30
        )
    assert "ipykernel" in refused.value.details()


def test_a_cell_can_be_interrupted(stub, notebook):
    start(stub, notebook)
    result = []
    worker = threading.Thread(
        target=lambda: result.extend(run(stub, notebook, "import time\ntime.sleep(60)"))
    )
    worker.start()
    time.sleep(1.5)
    assert stub.GetKernel(pb.KernelRequest(path=notebook), metadata=AUTH).state == "busy"
    stub.Interrupt(pb.KernelRequest(path=notebook), metadata=AUTH)
    worker.join(20)
    assert not worker.is_alive()
    assert result[-1]["status"] == "aborted"
    # The kernel is still there, with its state.
    assert run(stub, notebook, "1 + 1")[-2]["data"]["text/plain"] == "2"


def test_cancelling_the_call_interrupts_the_cell(stub, notebook):
    start(stub, notebook)
    call = stub.Execute(
        pb.ExecuteRequest(path=notebook, code="import time\ntime.sleep(60)"), metadata=AUTH
    )
    next(call)  # the input event: it is running
    call.cancel()
    deadline = time.monotonic() + 20
    state = "busy"
    while state == "busy" and time.monotonic() < deadline:
        time.sleep(0.3)
        state = stub.GetKernel(pb.KernelRequest(path=notebook), metadata=AUTH).state
    assert state == "idle"


def test_a_killed_kernel_is_reported_dead_and_can_restart(stub, notebook):
    start(stub, notebook)
    run(stub, notebook, "import os, signal\nos.kill(os.getpid(), signal.SIGKILL)", timeout=30)
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if stub.GetKernel(pb.KernelRequest(path=notebook), metadata=AUTH).state == "dead":
            break
        time.sleep(0.2)
    assert stub.GetKernel(pb.KernelRequest(path=notebook), metadata=AUTH).state == "dead"
    assert run(stub, notebook, "1")[-1]["status"] == "dead"
    info = stub.Restart(pb.StartKernelRequest(path=notebook), metadata=AUTH, timeout=90)
    assert info.state == "idle"
    assert run(stub, notebook, "2")[-2]["data"]["text/plain"] == "2"


def test_a_notebook_has_no_kernel_until_started_and_stop_ends_it(stub, notebook):
    assert stub.GetKernel(pb.KernelRequest(path=notebook), metadata=AUTH).state == "none"
    assert run(stub, notebook, "1")[-1]["status"] == "dead"
    start(stub, notebook)
    assert stub.Stop(pb.KernelRequest(path=notebook), metadata=AUTH).state == "none"


def test_a_relative_path_is_refused(stub):
    with pytest.raises(grpc.RpcError) as refused:
        stub.GetKernel(pb.KernelRequest(path="work.ipynb"), metadata=AUTH)
    assert refused.value.code() == grpc.StatusCode.INVALID_ARGUMENT


def test_the_kernel_runs_the_python_that_was_chosen(stub, notebook, tmp_path):
    """Not the runtime's own: a wrapper that marks its children shows which one started."""
    chosen = tmp_path / "chosen-python"
    chosen.write_text(f'#!/bin/sh\nCHOSEN_PYTHON=yes exec "{sys.executable}" "$@"\n')
    chosen.chmod(0o755)
    stub.StartKernel(
        pb.StartKernelRequest(path=notebook, python=str(chosen)), metadata=AUTH, timeout=90
    )
    events = run(stub, notebook, "import os\nprint(os.environ.get('CHOSEN_PYTHON'))")
    assert "".join(e["text"] for e in events if e["type"] == "stream").strip() == "yes"
