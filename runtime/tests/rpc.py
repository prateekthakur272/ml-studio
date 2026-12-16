"""The generated messages and stubs of every service, under one name each."""

from types import SimpleNamespace

from mlstudio.binder.v1 import service_manager_pb2, service_manager_pb2_grpc
from mlstudio.runtime.v1 import (
    camera_pb2,
    camera_pb2_grpc,
    inference_pb2,
    inference_pb2_grpc,
    inspector_pb2,
    inspector_pb2_grpc,
    tasks_pb2,
    tasks_pb2_grpc,
)

import services  # noqa: F401  (puts the generated bindings on sys.path)

_MESSAGES = (service_manager_pb2, inspector_pb2, inference_pb2, camera_pb2, tasks_pb2)

pb = SimpleNamespace(
    **{
        name: getattr(module, name)
        for module in _MESSAGES
        for name in module.DESCRIPTOR.message_types_by_name
    }
)

_STUBS = (
    service_manager_pb2_grpc.ServiceManagerStub,
    inspector_pb2_grpc.InspectorServiceStub,
    inference_pb2_grpc.InferenceServiceStub,
    camera_pb2_grpc.CameraServiceStub,
    tasks_pb2_grpc.TaskServiceStub,
)


class RuntimeStub:
    """Every method of every service on one channel."""

    def __init__(self, channel):
        for stub in _STUBS:
            self.__dict__.update(vars(stub(channel)))


pb_grpc = SimpleNamespace(RuntimeServiceStub=RuntimeStub)
