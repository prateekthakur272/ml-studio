"""TableService: looking at tabular files in place."""

from mlstudio.runtime.v1 import table_pb2 as pb
from mlstudio.runtime.v1 import table_pb2_grpc as pb_grpc

from adapters import tables
from services.common import adapt, dump


class Tables(pb_grpc.TableServiceServicer):
    def DescribeTable(self, request, context):
        return pb.DescribeTableResponse(
            description_json=dump(adapt(context, tables.describe, request.path))
        )

    def ReadPage(self, request, context):
        page = adapt(context, tables.read_page, request.path, request.query_json)
        return pb.ReadPageResponse(page_json=dump(page))

    def ProfileTable(self, request, context):
        found = adapt(context, tables.profile, request.path, request.query_json)
        return pb.ProfileTableResponse(profile_json=dump(found))
