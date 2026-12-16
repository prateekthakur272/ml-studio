"""Hosts every service in one process, on a Unix socket or loopback.

docs/architecture/migration.md: step 3 gives each its own process.
"""

import argparse
import json
import os
import signal
import sys
import threading
from concurrent import futures

import grpc
from mlstudio.binder.v1 import service_manager_pb2_grpc as manager_grpc
from mlstudio.runtime.v1 import camera_pb2_grpc as camera_grpc
from mlstudio.runtime.v1 import inference_pb2_grpc as inference_grpc
from mlstudio.runtime.v1 import inspector_pb2_grpc as inspector_grpc
from mlstudio.runtime.v1 import tasks_pb2_grpc as tasks_grpc

from services import PROTOCOL_VERSION, __version__
from services.camera import Camera
from services.common import TOKEN_ENV, TokenInterceptor
from services.inference import Inference
from services.inspector import Inspector
from services.log import log
from services.manager import ServiceManager
from services.task_service import Tasks
from services.tasks import TaskManager

# Encoded images may be up to 25 MiB (playground contract); gRPC's default is 4 MiB.
MAX_MESSAGE_BYTES = 32 * 1024 * 1024


def create_server(
    address: str, token: str, camera_backend=None
) -> tuple[grpc.Server, TaskManager, int]:
    tasks = TaskManager()
    server = grpc.server(
        futures.ThreadPoolExecutor(max_workers=16),
        interceptors=(TokenInterceptor(token),),
        options=(
            ("grpc.so_reuseport", 0),
            ("grpc.max_receive_message_length", MAX_MESSAGE_BYTES),
            ("grpc.max_send_message_length", MAX_MESSAGE_BYTES),
        ),
    )
    manager_grpc.add_ServiceManagerServicer_to_server(ServiceManager(), server)
    inspector_grpc.add_InspectorServiceServicer_to_server(Inspector(), server)
    inference_grpc.add_InferenceServiceServicer_to_server(Inference(camera_backend), server)
    camera_grpc.add_CameraServiceServicer_to_server(Camera(camera_backend), server)
    tasks_grpc.add_TaskServiceServicer_to_server(Tasks(tasks), server)
    port = server.add_insecure_port(address)
    return server, tasks, port


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="mlstudio-worker")
    transport = parser.add_mutually_exclusive_group(required=True)
    transport.add_argument("--socket", help="Unix domain socket path")
    transport.add_argument("--tcp", action="store_true", help="loopback TCP, random port")
    args = parser.parse_args(argv)

    token = os.environ.pop(TOKEN_ENV, "")
    if len(token) < 32:
        log("error", "INVALID_REQUEST", f"{TOKEN_ENV} is missing or too short")
        return 2

    address = f"unix:{args.socket}" if args.socket else "127.0.0.1:0"
    server, tasks, port = create_server(address, token)
    server.start()

    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())

    def watch_parent():
        # EOF on stdin means the application closed the pipe or died.
        sys.stdin.buffer.read()
        stop.set()

    threading.Thread(target=watch_parent, daemon=True).start()

    ready = {"event": "ready", "protocol_version": PROTOCOL_VERSION, "port": port}
    print(json.dumps(ready), flush=True)
    log("info", "WORKER_READY", f"worker {__version__} listening")

    stop.wait()
    tasks.cancel_all()
    server.stop(grace=1).wait()
    log("info", "WORKER_STOPPED", "worker shut down")
    return 0
