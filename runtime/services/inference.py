"""InferenceService: running a model."""

import threading

import grpc
from mlstudio.runtime.v1 import inference_pb2 as pb
from mlstudio.runtime.v1 import inference_pb2_grpc as pb_grpc

from adapters import registry
from adapters.base.errors import AdapterError
from services import benchmark
from services.common import abort, adapt, dump


class Inference(pb_grpc.InferenceServiceServicer):
    def __init__(self, camera_backend=None):
        self._camera_backend = camera_backend

    def DescribeModel(self, request, context):
        signature = adapt(context, _describe, request.path)
        return pb.DescribeModelResponse(signature_json=dump(signature))

    def RunInference(self, request, context):
        result = adapt(
            context,
            _run,
            request.path,
            request.mode,
            request.options_json,
            request.image,
            request.provider,
        )
        return pb.RunInferenceResponse(result_json=dump(result))

    def Generate(self, request, context):
        stop = threading.Event()
        context.add_callback(stop.set)  # the client stopped listening
        events = None
        try:
            adapter = registry.runner_for(request.path)
            if not hasattr(adapter, "generate"):
                raise AdapterError("INVALID_REQUEST", "This model does not generate text.")
            events = adapter.generate(request.path, request.request_json, stop)
            for event in events:
                if not context.is_active():
                    break
                yield pb.GenerateEvent(event_json=dump(event))
        except (AdapterError, ImportError, MemoryError) as error:
            abort(context, error)
        except grpc.RpcError:
            raise
        except Exception as error:
            if not stop.is_set():
                abort(context, error)
        finally:
            stop.set()
            if events is not None:
                events.close()

    def Benchmark(self, request, context):
        # A refused run (bad mode, wrong model) fails the call at once, from the cold run.
        stop = threading.Event()
        context.add_callback(stop.set)
        try:
            adapter = registry.runner_for(request.path)

            def run_once():
                return adapter.run_inference(
                    request.path,
                    request.mode,
                    request.options_json,
                    request.image,
                    request.provider,
                )

            for event in benchmark.measure(
                run_once,
                request.warmup,
                request.iterations,
                request.max_seconds,
                is_active=lambda: not stop.is_set() and context.is_active(),
            ):
                yield pb.BenchmarkEvent(event_json=dump(event))
        except (AdapterError, ImportError, MemoryError) as error:
            abort(context, error)
        except grpc.RpcError:
            raise
        except Exception as error:
            if not stop.is_set():
                abort(context, error)
        finally:
            stop.set()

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
                        result_json=dump(frame["result"]),
                        timestamp_unix_ms=frame["timestamp_unix_ms"],
                    )
        except (AdapterError, ImportError, MemoryError) as error:
            abort(context, error)
        except grpc.RpcError:
            raise
        except Exception as error:
            if not stop.is_set():
                abort(context, error)
        finally:
            stop.set()
            if frames is not None:
                frames.close()  # releases the camera


def _describe(path: str) -> dict:
    return registry.runner_for(path).describe_model(path)


def _run(path: str, mode: str, options_json: str, image: bytes, provider: str) -> dict:
    return registry.runner_for(path).run_inference(path, mode, options_json, image, provider)
