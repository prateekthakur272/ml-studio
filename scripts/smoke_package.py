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
from mlstudio.runtime.v1 import tasks_pb2 as tasks  # noqa: E402
from mlstudio.runtime.v1 import tasks_pb2_grpc as tasks_grpc  # noqa: E402

SYSTEM = platform.system()
BINDER = "mlstudio-binder" + (".exe" if SYSTEM == "Windows" else "")
FORMATS = {"gguf", "numpy", "onnx", "pytorch", "safetensors", "tflite"}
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


def check(app: Path, binder: Path) -> None:
    # Neither override may point the packaged binder back at the repository.
    env = {k: v for k, v in os.environ.items() if not k.startswith("ML_STUDIO_")}
    env["MLSTUDIO_TOKEN"] = TOKEN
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
            with tempfile.TemporaryDirectory() as folder:
                (Path(folder) / "images").mkdir()
                (Path(folder) / "images" / "a.jpg").write_bytes(b"")
                (Path(folder) / "data.yaml").write_text("names: [cat]\n")
                wanted = dataset.DescribeDatasetRequest(request_id="smoke", path=folder)
                reply = dataset_grpc.DatasetServiceStub(channel).DescribeDataset(wanted, **call)
                assert json.loads(reply.description_json)["format"] == "yolo", reply
                print("read a YOLO dataset")
            check_evaluation(channel, call)
            check_language_model(channel, call)
        # Closing stdin is how the app stops the binder.
        process.stdin.close()
        assert process.wait(timeout=30) == 0, f"binder exited with {process.returncode}"
    finally:
        watchdog.cancel()
        if process.poll() is None:
            process.kill()


def check_converter(app: Path) -> None:
    """The bundled converter starts. Only imports: no model is converted."""
    name = "mlstudio-converter" + (".exe" if SYSTEM == "Windows" else "")
    found = list(app.rglob(f"converter/{name}"))
    if not found:
        print("built without the converter")
        return
    done = subprocess.run([found[0], "--self-check"], capture_output=True, text=True, timeout=600)
    assert done.returncode == 0 and "converter ready" in done.stdout, done.stdout + done.stderr
    print("bundled converter starts")


def main() -> None:
    app, binder = release_app()
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as directory:
        copy = Path(directory) / app.name
        shutil.copytree(app, copy, symlinks=True)
        check(copy, binder)
        check_converter(copy)
    print("packaged binder and runtime work")


if __name__ == "__main__":
    main()
