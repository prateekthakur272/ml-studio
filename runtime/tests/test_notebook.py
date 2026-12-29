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
    # The wrapper stands in front of the real Python, which the kernel may read.
    from services.notebook import python_roots

    readable = [str(root) for root in python_roots(sys.executable)]
    stub.StartKernel(
        pb.StartKernelRequest(
            path=notebook,
            python=str(chosen),
            sandbox_json=json.dumps({"readable": readable}),
        ),
        metadata=AUTH,
        timeout=90,
    )
    events = run(stub, notebook, "import os\nprint(os.environ.get('CHOSEN_PYTHON'))")
    assert "".join(e["text"] for e in events if e["type"] == "stream").strip() == "yes"


# -- the sandbox ---------------------------------------------------------------

confining = pytest.mark.skipif(
    sys.platform != "darwin" and not __import__("shutil").which("bwrap"),
    reason="this system has no sandbox to test",
)


@pytest.fixture
def probe():
    """A file in the user's home folder, which no confined kernel may touch."""
    from pathlib import Path

    folder = Path.home() / ".mlstudio-sandbox-probe"
    folder.mkdir(exist_ok=True)
    (folder / "secret.txt").write_text("secret")
    yield folder
    for found in folder.iterdir():
        found.unlink()
    folder.rmdir()


def policy(**fields):

    return json.dumps(fields)


@confining
def test_a_kernel_is_confined_by_default(stub, tmp_path, probe, monkeypatch):
    monkeypatch.setenv("MLSTUDIO_TEST_SECRET", "hunter2")
    project = tmp_path / "project"
    project.mkdir()
    notebook = str(project / "work.ipynb")
    info = start(stub, notebook, sandbox_json=policy(writable=[str(project)]))
    assert info.sandbox == "confined"
    code = f"""
import os, socket
def attempt(name, action):
    try:
        action(); return name + ' ok'
    except Exception as error:
        return name + ' ' + type(error).__name__
print(attempt('read-home', lambda: open({str(probe / "secret.txt")!r}).read()))
print(attempt('write-home', lambda: open({str(probe / "new.txt")!r}, 'w').write('x')))
print(attempt('write-project', lambda: open({str(project / "out.txt")!r}, 'w').write('x')))
print(attempt('connect', lambda: socket.create_connection(('1.1.1.1', 53), timeout=2)))
print(attempt('listen', lambda: socket.socket().bind(('127.0.0.1', 0))))
print('secret', os.environ.get('MLSTUDIO_TEST_SECRET'))
print('home', os.environ['HOME'] != os.path.expanduser('~'))
"""
    said = "".join(e["text"] for e in run(stub, notebook, code) if e["type"] == "stream")
    lines = dict(line.rsplit(" ", 1) for line in said.strip().splitlines())
    assert lines["read-home"] == "PermissionError"
    assert lines["write-home"] == "PermissionError"
    assert lines["write-project"] == "ok"
    assert lines["connect"] == "PermissionError"
    assert lines["listen"] == "PermissionError"
    assert lines["secret"] == "None"  # nothing of ours reaches it
    assert (project / "out.txt").exists() and not (probe / "new.txt").exists()


@confining
def test_a_project_can_allow_the_network_and_more_folders(stub, tmp_path, probe):
    notebook = str(tmp_path / "work.ipynb")
    info = start(
        stub,
        notebook,
        sandbox_json=policy(network=True, readable=[str(probe)], writable=[str(tmp_path)]),
    )
    assert info.sandbox == "confined, network allowed"
    code = f"""
import socket
print(open({str(probe / "secret.txt")!r}).read())
socket.socket().bind(('127.0.0.1', 0))
print('bound')
"""
    said = "".join(e["text"] for e in run(stub, notebook, code) if e["type"] == "stream")
    assert said.split() == ["secret", "bound"]


@confining
def test_a_kernel_cannot_change_what_the_project_did_not_open_to_it(stub, tmp_path):
    project = tmp_path / "project"
    project.mkdir()
    elsewhere = tmp_path / "elsewhere"
    elsewhere.mkdir()
    notebook = str(project / "work.ipynb")
    start(stub, notebook, sandbox_json=policy(writable=[str(project)]))
    code = f"open({str(elsewhere / 'x.txt')!r}, 'w').write('x')"
    events = run(stub, notebook, code)
    assert next(e for e in events if e["type"] == "error")["ename"] == "PermissionError"
    assert not (elsewhere / "x.txt").exists()


def test_without_a_sandbox_on_this_system_it_says_so(stub, tmp_path, monkeypatch):
    from services import notebook as module

    monkeypatch.setattr(module, "confine", lambda command, *a, **k: (command, False))
    info = start(stub, str(tmp_path / "work.ipynb"))
    assert info.sandbox.startswith("none:")
    assert info.state == "idle"


@pytest.mark.parametrize(
    "bad",
    [
        "not json",
        "[]",
        json.dumps({"network": "yes"}),
        json.dumps({"readable": "/tmp"}),
        json.dumps({"writable": ["relative"]}),
        json.dumps({"readable": ["/tmp"] * 100}),
    ],
)
def test_a_bad_policy_is_refused(stub, tmp_path, bad):
    with pytest.raises(grpc.RpcError) as refused:
        start(stub, str(tmp_path / "work.ipynb"), sandbox_json=bad)
    assert refused.value.code() == grpc.StatusCode.INVALID_ARGUMENT


@confining
def test_a_kernel_cannot_change_the_projects_own_settings(stub, tmp_path):
    """The policy is inside the folder a kernel may write. It must not be able
    to rewrite it (or the trust list, or the environment), or the next run
    would not be confined."""
    project = tmp_path / "project"
    (project / ".mlstudio").mkdir(parents=True)
    policy_file = project / ".mlstudio" / "sandbox.json"
    policy_file.write_text('{"network": false}')
    notebook = str(project / "work.ipynb")
    start(stub, notebook, sandbox_json=policy(writable=[str(project)]))
    code = f"""
def attempt(name, action):
    try:
        action(); return name + ' ok'
    except Exception as error:
        return name + ' ' + type(error).__name__
print(attempt('read', lambda: open({str(policy_file)!r}).read()))
print(attempt('rewrite', lambda: open({str(policy_file)!r}, 'w').write('{{"network": true}}')))
print(attempt('add', lambda: open({str(project / ".mlstudio" / "new.json")!r}, 'w').write('x')))
print(attempt('elsewhere', lambda: open({str(project / "fine.txt")!r}, 'w').write('x')))
"""
    said = "".join(e["text"] for e in run(stub, notebook, code) if e["type"] == "stream")
    lines = dict(line.rsplit(" ", 1) for line in said.strip().splitlines())
    assert lines == {
        "read": "ok",
        "rewrite": "PermissionError",
        "add": "PermissionError",
        "elsewhere": "ok",
    }
    assert policy_file.read_text() == '{"network": false}'
