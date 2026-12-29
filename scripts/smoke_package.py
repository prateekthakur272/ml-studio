#!/usr/bin/env python3
"""Checks that the packaged release app's binder and runtime work on their own.

Run after `scripts/dev.py package`, with the runtime's Python (for gRPC):

    uv run --project runtime python scripts/smoke_package.py

The app is copied away from the build folder first, so nothing can be found in
the repository by accident. It does not open the window.
"""

import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.append(str(ROOT / "runtime" / "generated"))

import grpc  # noqa: E402
from mlstudio.binder.v1 import service_manager_pb2 as manager  # noqa: E402
from mlstudio.binder.v1 import service_manager_pb2_grpc as manager_grpc  # noqa: E402
from mlstudio.runtime.v1 import dataset_pb2 as dataset  # noqa: E402
from mlstudio.runtime.v1 import dataset_pb2_grpc as dataset_grpc  # noqa: E402
from mlstudio.runtime.v1 import inference_pb2 as inference  # noqa: E402
from mlstudio.runtime.v1 import inference_pb2_grpc as inference_grpc  # noqa: E402
from mlstudio.runtime.v1 import inspector_pb2 as inspector  # noqa: E402
from mlstudio.runtime.v1 import inspector_pb2_grpc as inspector_grpc  # noqa: E402
from mlstudio.runtime.v1 import notebook_pb2 as notebook  # noqa: E402
from mlstudio.runtime.v1 import notebook_pb2_grpc as notebook_grpc  # noqa: E402
from mlstudio.runtime.v1 import tasks_pb2 as tasks  # noqa: E402
from mlstudio.runtime.v1 import tasks_pb2_grpc as tasks_grpc  # noqa: E402

SYSTEM = platform.system()
BINDER = "mlstudio-binder" + (".exe" if SYSTEM == "Windows" else "")
FORMATS = {"gguf", "keras", "numpy", "onnx", "pytorch", "safetensors", "tflite"}
TOKEN = "s" * 40
TIMEOUT = 120.0  # a first start can be slow while the system scans new files


def release_app() -> tuple[Path, Path]:
    """The folder that is shipped, and the binder's place inside it."""
    build = ROOT / "desktop" / "build"
    if SYSTEM == "Darwin":
        products = build / "macos" / "Build" / "Products" / "Release"
        return next(products.glob("*.app")), Path("Contents", "Helpers", BINDER)
    if SYSTEM == "Windows":
        return build / "windows" / "x64" / "runner" / "Release", Path(BINDER)
    return next((build / "linux").glob("*/release/bundle")), Path(BINDER)


def check_language_model(channel, call: dict) -> None:
    """A model answers from inside the package, in its own sandboxed process.

    Needs a GGUF file: ML_STUDIO_TEST_GGUF=/path/to/model.gguf."""
    model = os.environ.get("ML_STUDIO_TEST_GGUF")
    if not model:
        print("skipped the language model: no GGUF file named")
        return
    stub = inference_grpc.InferenceServiceStub(channel)
    request = {"mode": "completion", "prompt": "Once", "max_tokens": 6, "temperature": 0}
    wanted = inference.GenerateRequest(
        request_id="smoke", path=model, request_json=json.dumps(request)
    )
    events = [json.loads(e.event_json) for e in stub.Generate(wanted, **call)]
    assert events[-1]["event"] == "done" and events[-1]["stats"]["tokens"] == 6, events[-1]
    print("a language model answered: 6 tokens")


def check_evaluation(channel, call: dict) -> None:
    """Scores a tiny detector written here, which needs the scoring library."""
    import numpy as np
    import onnx
    from onnx import TensorProto, helper
    from PIL import Image

    with tempfile.TemporaryDirectory() as directory:
        folder = Path(directory).resolve()
        (folder / "data" / "images").mkdir(parents=True)
        (folder / "data" / "labels").mkdir()
        Image.new("RGB", (32, 32)).save(folder / "data" / "images" / "a.png")
        (folder / "data" / "labels" / "a.txt").write_text("0 0.5 0.5 0.5 0.5\n")
        (folder / "data" / "data.yaml").write_text("names: [thing]\n")
        boxes = np.array([[[8, 8, 24, 24, 0.9, 0]]], np.float32)
        constant = onnx.numpy_helper.from_array(boxes)
        graph = helper.make_graph(
            [helper.make_node("Constant", [], ["out"], value=constant)],
            "g",
            [helper.make_tensor_value_info("images", TensorProto.FLOAT, [1, 3, 32, 32])],
            [helper.make_tensor_value_info("out", TensorProto.FLOAT, [1, 1, 6])],
        )
        model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
        model.ir_version = 9
        helper.set_model_props(model, {"names": "{0: 'thing'}", "task": "detect"})
        onnx.save(model, folder / "model.onnx")
        config = {
            "model": str(folder / "model.onnx"),
            "dataset": str(folder / "data"),
            "output": str(folder / "result.json"),
            "options": {"detection": {"layout": "rows6"}},
        }
        stub = tasks_grpc.TaskServiceStub(channel)
        start = tasks.StartTaskRequest(
            request_id="smoke",
            task_id="smoke",
            task_type="evaluate.model",
            configuration_json=json.dumps(config).encode(),
        )
        stub.StartTask(start, **call)
        events = stub.StreamTaskEvents(tasks.StreamTaskEventsRequest(task_id="smoke"), **call)
        last = [json.loads(event.payload_json) for event in events][-1]
        assert last["status"] == "completed", last
        score = json.loads((folder / "result.json").read_text())["metrics"]["map50"]
        assert score == 1.0, score
        print("evaluated a detector: mAP@0.5 is 1.0")


def check_notebook(channel, call: dict) -> None:
    """A notebook kernel starts and runs a cell, from inside the package. The
    kernel uses this script's own Python, which has ipykernel (the packaged
    runtime has none: kernels run in a Python of the user's)."""
    stub = notebook_grpc.NotebookServiceStub(channel)
    path = str(Path(tempfile.gettempdir()) / "smoke.ipynb")
    started = stub.StartKernel(
        notebook.StartKernelRequest(request_id="smoke", path=path, python=sys.executable),
        **{**call, "timeout": 180.0},
    )
    assert started.state == "idle", started
    try:
        request = notebook.ExecuteRequest(request_id="s", path=path, code="6 * 7")
        events = [json.loads(e.event_json) for e in stub.Execute(request, **call)]
        assert any(e.get("data", {}).get("text/plain") == "42" for e in events), events
        print("ran a notebook cell on a kernel")
    finally:
        stub.Stop(notebook.KernelRequest(request_id="smoke", path=path), **call)


def check_needs_a_project(channel, call: dict) -> None:
    """Services run on a project's own Python, so a call that names none is refused."""
    import grpc as grpc_module

    models = inspector_grpc.InspectorServiceStub(channel)
    try:
        models.InspectArtifact(inspector.InspectArtifactRequest(path="/none.onnx"), **call)
    except grpc_module.RpcError as error:
        trailers = dict(error.trailing_metadata() or ())
        assert trailers.get("x-mlstudio-error-code") == "PROJECT_REQUIRED", trailers
        print("a call without a project is refused")
    else:
        raise AssertionError("an inspector call without a project was served")


def check_environment(channel, call: dict, folder: str) -> Path | None:
    """First run, from the package: the project's environment is made on a Python
    that the bundled uv downloads, with ML Studio's own libraries in it. Needs the
    internet, so only with ML_STUDIO_SMOKE_NETWORK=1. The binder runs with a PATH
    that has no uv, so only the bundled one can be the one used."""
    if not os.environ.get("ML_STUDIO_SMOKE_NETWORK"):
        print("skipped making an environment (set ML_STUDIO_SMOKE_NETWORK=1)")
        return None
    project = Path(folder) / "project"
    project.mkdir()
    configuration = {"project": str(project), "python_dir": str(Path(folder) / "python")}
    # Making the environment cannot run on the environment: the app-wide process does it.
    app_wide = {**call, "metadata": [*call["metadata"], ("x-mlstudio-scope", "app")]}
    stub = tasks_grpc.TaskServiceStub(channel)
    stub.StartTask(
        tasks.StartTaskRequest(
            task_id="env",
            task_type="project_env.sync",
            configuration_json=json.dumps(configuration).encode(),
        ),
        **app_wide,
    )
    last = {}
    for event in stub.StreamTaskEvents(tasks.StreamTaskEventsRequest(task_id="env"), **app_wide):
        if event.event_type == "status":
            last = json.loads(event.payload_json)
    assert last.get("status") == "completed", last
    python = Path(last["python"])
    # The project's own interpreter, inside the project: not one on the machine.
    assert python.is_file() and str(python).startswith(str(project)), last
    done = subprocess.run(
        [python, "-c", "import sys, ipykernel, grpc, onnxruntime; print(sys.base_prefix)"],
        capture_output=True,
        text=True,
        timeout=60,
    )
    assert done.returncode == 0 and str(Path(folder) / "python") in done.stdout, done
    print("made a project environment on a downloaded Python")
    return project


def check_uv(app: Path) -> None:
    """The uv that notebooks use to make environments is in the package and runs."""
    name = "uv.exe" if SYSTEM == "Windows" else "uv"
    found = list(app.rglob(f"runtime/uv/{name}"))
    assert found, "the package has no uv, so notebook environments need one installed"
    done = subprocess.run([found[0], "--version"], capture_output=True, text=True, timeout=60)
    assert done.returncode == 0 and done.stdout.startswith("uv "), done.stdout + done.stderr
    assert (found[0].parent / "NOTICE.txt").is_file(), "uv ships without its notice"
    print(f"bundled {done.stdout.strip()}")


def check(app: Path, binder: Path) -> None:
    # Neither override may point the packaged binder back at the repository.
    env = {k: v for k, v in os.environ.items() if not k.startswith("ML_STUDIO_")}
    env["MLSTUDIO_TOKEN"] = TOKEN
    # No uv of the machine's may be found: the one in the package must be used.
    env["PATH"] = os.pathsep.join(
        part for part in env.get("PATH", "").split(os.pathsep) if not shutil.which("uv", path=part)
    )
    process = subprocess.Popen(
        [app / binder, "--tcp"],
        cwd=app.parent,
        env=env,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
    )
    watchdog = threading.Timer(TIMEOUT, process.kill)
    watchdog.start()
    try:
        port = json.loads(process.stdout.readline())["port"]
        with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
            call = {"metadata": [("x-mlstudio-token", TOKEN)], "timeout": TIMEOUT}
            services = manager_grpc.ServiceManagerStub(channel)
            health = services.GetHealth(manager.HealthRequest(), **call)
            assert health.ready, health
            assert Path(health.python_executable).parent.parent.name == "runtime", health
            found = {f.id for f in services.GetCapabilities(
                manager.CapabilitiesRequest(), **call).formats}  # fmt: skip
            assert found == FORMATS, f"formats: {sorted(found)}"

            check_needs_a_project(channel, call)
            with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
                project = check_environment(channel, call, folder)
                if project is None:
                    print('skipped the services that run on a project (needs the network)')
                else:
                    call = {
                        **call,
                        'metadata': [*call['metadata'], ('x-mlstudio-project', str(project))],
                    }
                    # Reading real models loads the native libraries behind each format.
                    models = inspector_grpc.InspectorServiceStub(channel)
                    for pattern in ("onnx/*.onnx", "formats/tflite/image_float/*.tflite"):
                        model = sorted((ROOT / "runtime" / "fixtures").glob(pattern))[0]
                        request = inspector.InspectArtifactRequest(request_id="smoke", path=str(model))
                        reply = models.InspectArtifact(request, **call)
                        wanted = inspector.GetGraphRequest(request_id="smoke", path=str(model))
                        graph = b"".join(chunk.data for chunk in models.GetGraph(wanted, **call))
                        assert reply.node_count and json.loads(graph), f"{model.name}: {reply}"
                        print(f"inspected {model.name}: {reply.format}, {reply.node_count} nodes")
                    # A YOLO dataset needs the YAML library, imported only when used.
                    with tempfile.TemporaryDirectory() as data:
                        (Path(data) / "images").mkdir()
                        (Path(data) / "images" / "a.jpg").write_bytes(b"")
                        (Path(data) / "data.yaml").write_text("names: [cat]\n")
                        wanted = dataset.DescribeDatasetRequest(request_id="smoke", path=data)
                        reply = dataset_grpc.DatasetServiceStub(channel).DescribeDataset(wanted, **call)
                        assert json.loads(reply.description_json)["format"] == "yolo", reply
                        print("read a YOLO dataset")
                    check_evaluation(channel, call)
                    check_language_model(channel, call)
                    check_notebook(channel, call)
        # Closing stdin is how the app stops the binder.
        process.stdin.close()
        assert process.wait(timeout=30) == 0, f"binder exited with {process.returncode}"
    finally:
        watchdog.cancel()
        if process.poll() is None:
            process.kill()


def check_scripts(app: Path) -> None:
    """Our scripts for a project's Python are in the package and are valid."""
    found = list(app.rglob("runtime/scripts/export.py"))
    assert found, "the package has no scripts folder, so training and loading cannot run"
    for script in found[0].parent.glob("*.py"):
        compile(script.read_text(), str(script), "exec")
    print("bundled scripts for a project's Python")


def check_source(app: Path) -> None:
    """The runtime's own code and its list of libraries are in the package: the
    services start from them on each project's Python."""
    found = list(app.rglob("runtime/run_service.py"))
    assert found, "the package has no runtime source, so services cannot run on a project"
    root = found[0].parent
    for name in ("services/server.py", "adapters/registry.py", "generated/mlstudio"):
        assert (root / name).exists(), f"the package lacks {name}"
    listed = (root / "runtime-requirements.txt").read_text()
    assert "grpcio" in listed and "llama-cpp-python" not in listed, listed
    print("bundled the runtime's source and its libraries list")


def main() -> None:
    app, binder = release_app()
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as directory:
        copy = Path(directory) / app.name
        shutil.copytree(app, copy, symlinks=True)
        check(copy, binder)
        check_uv(copy)
        check_scripts(copy)
        check_source(copy)
    print("packaged binder and runtime work")


if __name__ == "__main__":
    main()
