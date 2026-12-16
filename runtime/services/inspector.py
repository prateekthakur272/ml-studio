"""InspectorService: read-only inspection of model files."""

import inspect

from mlstudio.runtime.v1 import inspector_pb2 as pb
from mlstudio.runtime.v1 import inspector_pb2_grpc as pb_grpc

from adapters import registry
from adapters.base.tensors import json_value
from services.common import adapt, dump

CHUNK_BYTES = 1 << 20


class Inspector(pb_grpc.InspectorServiceServicer):
    def InspectArtifact(self, request, context):
        return pb.InspectArtifactResponse(**adapt(context, _inspect, request.path))

    def GetGraph(self, request, context):
        ir = adapt(context, _graph, request.path)
        data = adapt(context, dump, ir).encode()
        for start in range(0, len(data), CHUNK_BYTES):
            yield pb.GraphChunk(data=data[start : start + CHUNK_BYTES])

    def ReadTensorSlice(self, request, context):
        result = adapt(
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
            values_json=dump(result["values"]),
            exact=result["exact"],
            note=result.get("note", ""),
        )

    def GetTensorStats(self, request, context):
        stats = adapt(context, _tensor_stats, request.path, request.tensor_name, context.is_active)
        # A sum of huge values can overflow: non-finite statistics become strings.
        stats = {key: json_value(value) for key, value in stats.items()}
        return pb.GetTensorStatsResponse(stats_json=dump(stats))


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
