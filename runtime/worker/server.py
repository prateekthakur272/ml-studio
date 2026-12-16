"""gRPC server bound to a Unix socket or loopback, authenticated by token."""

import argparse
import hmac
import inspect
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

from adapters import onnx_runtime, registry
from adapters.base.errors import AdapterError
from adapters.base.tensors import json_value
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
    "INVALID_REQUEST": grpc.StatusCode.INVALID_ARGUMENT,
    # FAILED_PRECONDITION, not UNAVAILABLE: clients retry UNAVAILABLE as if the worker were down.
    "DEVICE_UNAVAILABLE": grpc.StatusCode.FAILED_PRECONDITION,
    "UNSAFE_FORMAT_REQUIRES_CONSENT": grpc.StatusCode.FAILED_PRECONDITION,
    "INTERNAL_ERROR": grpc.StatusCode.INTERNAL,
}
# Encoded images may be up to 25 MiB (playground contract); gRPC's default is 4 MiB.
MAX_MESSAGE_BYTES = 32 * 1024 * 1024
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
    def __init__(self, tasks: TaskManager, camera_backend=None):
        self._tasks = tasks
        self._camera_backend = camera_backend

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
            supported_operations=capabilities.operations(),
            frameworks=capabilities.installed_frameworks(),
        )

    def InspectArtifact(self, request, context):
        return pb.InspectArtifactResponse(**self._adapt(context, _inspect, request.path))

    def GetGraph(self, request, context):
        ir = self._adapt(context, _graph, request.path)
        data = self._adapt(context, _dump, ir).encode()
        for start in range(0, len(data), CHUNK_BYTES):
            yield pb.GraphChunk(data=data[start : start + CHUNK_BYTES])

    def ReadTensorSlice(self, request, context):
        result = self._adapt(
            context,
            _read_slice,
            request.path,
            request.tensor_name,
            list(request.starts),
            list(request.lengths),
        )
        return pb.ReadTensorSliceResponse(
            dtype=result["dtype"],
            shape=result["shape"],
            values_json=_dump(result["values"]),
            exact=result["exact"],
            note=result.get("note", ""),
        )

    def GetTensorStats(self, request, context):
        stats = self._adapt(
            context, _tensor_stats, request.path, request.tensor_name, context.is_active
        )
        # A sum of huge values can overflow: non-finite statistics become strings.
        stats = {key: json_value(value) for key, value in stats.items()}
        return pb.GetTensorStatsResponse(stats_json=_dump(stats))

    def DescribeModel(self, request, context):
        signature = self._adapt(context, _describe, request.path)
        return pb.DescribeModelResponse(signature_json=_dump(signature))

    def RunInference(self, request, context):
        result = self._adapt(
            context,
            _run,
            request.path,
            request.mode,
            request.options_json,
            request.image,
            request.provider,
        )
        return pb.RunInferenceResponse(result_json=_dump(result))

    def ListCameras(self, request, context):
        cameras, problem = self._adapt(context, onnx_runtime.list_cameras, self._camera_backend)
        return pb.ListCamerasResponse(
            cameras=[pb.CameraInfo(index=c["index"], name=c["name"]) for c in cameras],
            problem=problem,
        )

    def StreamCamera(self, request, context):
        stop = threading.Event()
        context.add_callback(stop.set)  # wakes the stream promptly when the client cancels
        frames = None
        try:
            adapter = registry.runner_for(request.path)
            # The fake camera used by tests; real runs use the adapter's default.
            backend = {} if self._camera_backend is None else {"backend": self._camera_backend}
            frames = adapter.stream_camera(
                request.path,
                request.camera_index,
                request.options_json,
                request.provider,
                request.max_fps,
                stop,
                **backend,
            )
            for frame in frames:
                if stop.is_set() or not context.is_active():
                    break
                if "error" in frame:
                    yield pb.CameraFrame(
                        error=frame["error"], timestamp_unix_ms=frame["timestamp_unix_ms"]
                    )
                else:
                    yield pb.CameraFrame(
                        jpeg=frame["jpeg"],
                        result_json=_dump(frame["result"]),
                        timestamp_unix_ms=frame["timestamp_unix_ms"],
                    )
        except (AdapterError, ImportError, MemoryError) as error:
            self._abort(context, error)
        except grpc.RpcError:
            raise
        except Exception as error:
            if not stop.is_set():
                self._abort(context, error)
        finally:
            stop.set()
            if frames is not None:
                frames.close()  # releases the camera

    @staticmethod
    def _abort(context, error):
        """Turns an adapter or unexpected failure into a coded gRPC error."""
        if isinstance(error, AdapterError):
            code, message = error.code, str(error)
        elif isinstance(error, ImportError):
            code, message = "DEPENDENCY_MISSING", "A package needed for this feature is missing."
        elif isinstance(error, MemoryError):
            code, message = "RESOURCE_EXHAUSTED", "Not enough memory."
        else:
            # Never echo the exception text: it can contain paths or data.
            code, message = "INTERNAL_ERROR", "The worker failed unexpectedly."
        log("warning" if code != "INTERNAL_ERROR" else "error", code, message)
        context.set_trailing_metadata(((ERROR_HEADER, code),))
        context.abort(_ADAPTER_STATUS[code], message)

    @classmethod
    def _adapt(cls, context, operation, *arguments):
        """Runs an adapter call and turns its errors into coded gRPC errors."""
        try:
            return operation(*arguments)
        except (AdapterError, ImportError, MemoryError) as error:
            cls._abort(context, error)
        except Exception as error:
            log("error", "INTERNAL_ERROR", f"unexpected {type(error).__name__}")
            cls._abort(context, error)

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


def _inspect(path: str) -> dict:
    found = registry.resolve(path)
    result = found.adapter.inspect(path)
    if found.note:
        result = {**result, "warnings": [*result["warnings"], found.note]}
    return result


def _graph(path: str) -> dict:
    found = registry.resolve(path)
    ir, _ = found.adapter.convert(path)
    if found.note:
        ir["model"]["warnings"].append(found.note)
    return ir


def _read_slice(path: str, name: str, starts: list[int], lengths: list[int]) -> dict:
    return registry.detect(path).read_tensor_slice(path, name, starts, lengths)


def _tensor_stats(path: str, name: str, is_active) -> dict:
    method = registry.detect(path).tensor_stats
    # Cancellation between chunks, for the adapters that accept the check.
    if "is_active" in inspect.signature(method).parameters:
        return method(path, name, is_active=is_active)
    return method(path, name)


def _describe(path: str) -> dict:
    return registry.runner_for(path).describe_model(path)


def _run(path: str, mode: str, options_json: str, image: bytes, provider: str) -> dict:
    return registry.runner_for(path).run_inference(path, mode, options_json, image, provider)


def _dump(value) -> str:
    return json.dumps(value, separators=(",", ":"), allow_nan=False)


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
    pb_grpc.add_RuntimeServiceServicer_to_server(RuntimeService(tasks, camera_backend), server)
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
