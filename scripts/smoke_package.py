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
from mlstudio.runtime.v1 import inspector_pb2 as inspector  # noqa: E402
from mlstudio.runtime.v1 import inspector_pb2_grpc as inspector_grpc  # noqa: E402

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
        # Closing stdin is how the app stops the binder.
        process.stdin.close()
        assert process.wait(timeout=30) == 0, f"binder exited with {process.returncode}"
    finally:
        watchdog.cancel()
        if process.poll() is None:
            process.kill()


def main() -> None:
    app, binder = release_app()
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as directory:
        copy = Path(directory) / app.name
        shutil.copytree(app, copy, symlinks=True)
        check(copy, binder)
    print("packaged binder and runtime work")


if __name__ == "__main__":
    main()
