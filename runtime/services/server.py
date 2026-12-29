"""Hosts some of the runtime's services in one process, on a Unix socket or
loopback. The host starts one process per role, so a crash
or a runaway model takes down only its own role. `all` hosts everything, for
tests and for running the runtime on its own.
"""

import argparse
import faulthandler
import json
import os
import signal
import sys
import threading
from concurrent import futures

import grpc
from mlstudio.binder.v1 import service_manager_pb2_grpc as manager_grpc
from mlstudio.runtime.v1 import camera_pb2_grpc as camera_grpc
from mlstudio.runtime.v1 import dataset_pb2_grpc as dataset_grpc
from mlstudio.runtime.v1 import inference_pb2_grpc as inference_grpc
from mlstudio.runtime.v1 import inspector_pb2_grpc as inspector_grpc
from mlstudio.runtime.v1 import notebook_pb2_grpc as notebook_grpc
from mlstudio.runtime.v1 import table_pb2_grpc as table_grpc
from mlstudio.runtime.v1 import tasks_pb2_grpc as tasks_grpc

from adapters import llm
from services import PROTOCOL_VERSION, __version__
from services.camera import Camera
from services.common import TOKEN_ENV, TokenInterceptor
from services.datasets import Datasets
from services.inference import Inference
from services.inspector import Inspector
from services.log import log
from services.manager import ServiceManager
from services.notebook import Notebook
from services.tables import Tables
from services.task_service import Tasks
from services.tasks import TaskManager

# Encoded images may be up to 25 MiB (playground contract); gRPC's default is 4 MiB.
MAX_MESSAGE_BYTES = 32 * 1024 * 1024
# More than the 16 threads (open streams wait here too), but bounded, so a
# runaway client gets RESOURCE_EXHAUSTED instead of an ever-growing queue.
MAX_CONCURRENT_RPCS = 64


def _manager(server, camera_backend, tasks):
    manager_grpc.add_ServiceManagerServicer_to_server(ServiceManager(), server)


def _inspector(server, camera_backend, tasks):
    inspector_grpc.add_InspectorServiceServicer_to_server(Inspector(), server)


def _datasets(server, camera_backend, tasks):
    dataset_grpc.add_DatasetServiceServicer_to_server(Datasets(), server)


def _tables(server, camera_backend, tasks):
    table_grpc.add_TableServiceServicer_to_server(Tables(), server)


def _inference(server, camera_backend, tasks):
    inference_grpc.add_InferenceServiceServicer_to_server(Inference(camera_backend), server)


def _camera(server, camera_backend, tasks):
    camera_grpc.add_CameraServiceServicer_to_server(Camera(camera_backend), server)


# Services with processes of their own to end at shutdown.
_closers: list = []


def _notebook(server, camera_backend, tasks):
    service = Notebook()
    _closers.append(service.shutdown)
    notebook_grpc.add_NotebookServiceServicer_to_server(service, server)


def _tasks(server, camera_backend, tasks):
    tasks_grpc.add_TaskServiceServicer_to_server(Tasks(tasks), server)


# Which services each process role hosts.
ROLES = {
    "manager": [_manager],
    "inspector": [_inspector],
    "datasets": [_datasets],
    "tables": [_tables],
    "inference": [_inference],
    "camera": [_camera],
    "notebook": [_notebook],
    "tasks": [_tasks],
}
ROLES["all"] = [register for role in list(ROLES.values()) for register in role]


def create_server(
    address: str, token: str, camera_backend=None, role: str = "all"
) -> tuple[grpc.Server, TaskManager, int]:
    tasks = TaskManager()
    server = grpc.server(
        futures.ThreadPoolExecutor(max_workers=16),
        maximum_concurrent_rpcs=MAX_CONCURRENT_RPCS,
        interceptors=(TokenInterceptor(token),),
        options=(
            ("grpc.so_reuseport", 0),
            ("grpc.max_receive_message_length", MAX_MESSAGE_BYTES),
            ("grpc.max_send_message_length", MAX_MESSAGE_BYTES),
        ),
    )
    for register in ROLES[role]:
        register(server, camera_backend, tasks)
    port = server.add_insecure_port(address)
    return server, tasks, port


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="mlstudio-worker")
    transport = parser.add_mutually_exclusive_group(required=True)
    transport.add_argument("--socket", help="Unix domain socket path")
    transport.add_argument("--tcp", action="store_true", help="loopback TCP, random port")
    parser.add_argument(
        "--role", choices=sorted(ROLES), default="all", help="which services this process hosts"
    )
    args = parser.parse_args(argv)
    faulthandler.enable()  # a native crash leaves a traceback in the log
    threading.excepthook = lambda a: log(
        "error",
        "INTERNAL_ERROR",
        f"thread {a.thread.name if a.thread else '?'}: {a.exc_type.__name__}: {a.exc_value}",
    )

    token = os.environ.pop(TOKEN_ENV, "")
    if len(token) < 32:
        log("error", "INVALID_REQUEST", f"{TOKEN_ENV} is missing or too short")
        return 2

    address = f"unix:{args.socket}" if args.socket else "127.0.0.1:0"
    server, tasks, port = create_server(address, token, role=args.role)
    server.start()

    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())

    def watch_parent():
        # EOF on stdin means the application closed the pipe or died.
        try:
            sys.stdin.buffer.read()
        except (OSError, ValueError):
            pass  # a broken pipe means the same as EOF
        finally:
            stop.set()

    threading.Thread(target=watch_parent, daemon=True).start()

    ready = {"event": "ready", "protocol_version": PROTOCOL_VERSION, "port": port}
    print(json.dumps(ready), flush=True)
    log("info", "WORKER_READY", f"worker {__version__} ({args.role}) listening")

    stop.wait()
    # Each step must run even if the one before fails, or the process hangs.
    for step in (tasks.cancel_all, llm.shutdown, *_closers):
        try:
            step()
        except Exception as error:
            log("error", "INTERNAL_ERROR", f"shutdown: {type(error).__name__}: {error}")
    server.stop(grace=1).wait()
    log("info", "WORKER_STOPPED", "worker shut down")
    return 0
