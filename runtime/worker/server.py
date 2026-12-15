"""gRPC server bound to a Unix socket or loopback, authenticated by token."""

import argparse
import hmac
import json
import os
import platform
import signal
import sys
import threading
from concurrent import futures

import grpc
from mlstudio.runtime.v1 import runtime_pb2 as pb
from mlstudio.runtime.v1 import runtime_pb2_grpc as pb_grpc

from adapters import onnx_adapter
from adapters.base.errors import AdapterError
from worker import PROTOCOL_VERSION, __version__, capabilities
from worker.log import log
from worker.tasks import TaskError, TaskManager

TOKEN_ENV = "MLSTUDIO_TOKEN"
TOKEN_HEADER = "x-mlstudio-token"
ERROR_HEADER = "x-mlstudio-error-code"
CHUNK_BYTES = 1 << 20
_ADAPTER_STATUS = {
    "ARTIFACT_NOT_FOUND": grpc.StatusCode.NOT_FOUND,
    "ARTIFACT_CORRUPT": grpc.StatusCode.INVALID_ARGUMENT,
    "UNSUPPORTED_FORMAT": grpc.StatusCode.INVALID_ARGUMENT,
    "DEPENDENCY_MISSING": grpc.StatusCode.FAILED_PRECONDITION,
    "RESOURCE_EXHAUSTED": grpc.StatusCode.RESOURCE_EXHAUSTED,
}
_STATUS = {
    "invalid": grpc.StatusCode.INVALID_ARGUMENT,
    "exists": grpc.StatusCode.ALREADY_EXISTS,
    "exhausted": grpc.StatusCode.RESOURCE_EXHAUSTED,
    "unknown": grpc.StatusCode.NOT_FOUND,
}


class TokenInterceptor(grpc.ServerInterceptor):
    def __init__(self, token: str):
        self._token = token.encode()

    def intercept_service(self, continuation, details):
        sent = dict(details.invocation_metadata or ()).get(TOKEN_HEADER, "")
        if hmac.compare_digest(sent.encode(), self._token):
            return continuation(details)
        handler = continuation(details)
        if handler is None:
            return None

        def deny(request, context):
            context.abort(grpc.StatusCode.UNAUTHENTICATED, "invalid token")

        factory = (
            grpc.unary_stream_rpc_method_handler
            if handler.response_streaming
            else grpc.unary_unary_rpc_method_handler
        )
        return factory(
            deny,
            request_deserializer=handler.request_deserializer,
            response_serializer=handler.response_serializer,
        )


class RuntimeService(pb_grpc.RuntimeServiceServicer):
    def __init__(self, tasks: TaskManager):
        self._tasks = tasks

    def GetHealth(self, request, context):
        return pb.HealthResponse(
            worker_version=__version__,
            ready=True,
            protocol_version=PROTOCOL_VERSION,
            python_version=platform.python_version(),
            python_executable=sys.executable,
        )

    def GetCapabilities(self, request, context):
        return pb.CapabilitiesResponse(
            supported_formats=capabilities.supported_formats(),
            supported_operations=capabilities.OPERATIONS,
            frameworks=capabilities.installed_frameworks(),
        )

    def InspectArtifact(self, request, context):
        return pb.InspectArtifactResponse(
            **self._adapt(context, onnx_adapter.inspect, request.path)
        )

    def GetGraph(self, request, context):
        ir, _ = self._adapt(context, onnx_adapter.convert, request.path)
        data = json.dumps(ir, separators=(",", ":"), allow_nan=False).encode()
        for start in range(0, len(data), CHUNK_BYTES):
            yield pb.GraphChunk(data=data[start : start + CHUNK_BYTES])

    @staticmethod
    def _adapt(context, operation, path):
        """Runs an adapter call and turns its errors into coded gRPC errors."""
        try:
            return operation(path)
        except AdapterError as error:
            log("warning", error.code, str(error))
            context.set_trailing_metadata(((ERROR_HEADER, error.code),))
            context.abort(_ADAPTER_STATUS[error.code], str(error))

    def StartTask(self, request, context):
        try:
            task = self._tasks.start(request.task_id, request.task_type, request.configuration_json)
        except TaskError as error:
            context.abort(_STATUS[error.reason], str(error))
        return pb.StartTaskResponse(task_id=task.task_id, status="running")

    def CancelTask(self, request, context):
        return pb.CancelTaskResponse(accepted=self._tasks.cancel(request.task_id))

    def StreamTaskEvents(self, request, context):
        try:
            for event_type, stamp, payload in self._tasks.events(
                request.task_id, context.is_active
            ):
                yield pb.TaskEvent(
                    task_id=request.task_id,
                    event_type=event_type,
                    timestamp_unix_ms=stamp,
                    payload_json=payload,
                )
        except TaskError as error:
            context.abort(_STATUS[error.reason], str(error))


def create_server(address: str, token: str) -> tuple[grpc.Server, TaskManager, int]:
    tasks = TaskManager()
    server = grpc.server(
        futures.ThreadPoolExecutor(max_workers=16),
        interceptors=(TokenInterceptor(token),),
        options=(("grpc.so_reuseport", 0),),
    )
    pb_grpc.add_RuntimeServiceServicer_to_server(RuntimeService(tasks), server)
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
