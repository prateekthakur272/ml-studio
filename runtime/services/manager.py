"""ServiceManager: health and capabilities of the whole runtime."""

import platform
import sys

from mlstudio.binder.v1 import service_manager_pb2 as pb
from mlstudio.binder.v1 import service_manager_pb2_grpc as pb_grpc

from services import PROTOCOL_VERSION, __version__, capabilities


class ServiceManager(pb_grpc.ServiceManagerServicer):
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
            formats=[pb.FormatInfo(**entry) for entry in capabilities.formats()],
        )
