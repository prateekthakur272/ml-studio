"""CameraService: the camera devices."""

from mlstudio.runtime.v1 import camera_pb2 as pb
from mlstudio.runtime.v1 import camera_pb2_grpc as pb_grpc

from adapters import onnx_runtime
from services.common import adapt


class Camera(pb_grpc.CameraServiceServicer):
    def __init__(self, camera_backend=None):
        self._camera_backend = camera_backend

    def ListCameras(self, request, context):
        cameras, problem = adapt(context, onnx_runtime.list_cameras, self._camera_backend)
        return pb.ListCamerasResponse(
            cameras=[pb.CameraInfo(index=c["index"], name=c["name"]) for c in cameras],
            problem=problem,
        )
