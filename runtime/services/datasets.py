"""DatasetService: read-only access to a dataset on disk."""

from mlstudio.runtime.v1 import dataset_pb2 as pb
from mlstudio.runtime.v1 import dataset_pb2_grpc as pb_grpc

from adapters import datasets
from services.common import adapt, dump


class Datasets(pb_grpc.DatasetServiceServicer):
    def DescribeDataset(self, request, context):
        found = adapt(
            context, datasets.describe, request.path, request.options_json, request.refresh
        )
        return pb.DescribeDatasetResponse(description_json=dump(found))

    def ListSamples(self, request, context):
        chosen = request.class_index if request.HasField("class_index") else None
        page = adapt(
            context,
            datasets.list_samples,
            request.path,
            request.options_json,
            request.split,
            chosen,
            request.problems_only,
            request.offset,
            request.limit,
        )
        return pb.ListSamplesResponse(page_json=dump(page))

    def ReadSample(self, request, context):
        image, sample = adapt(
            context,
            datasets.read_sample,
            request.path,
            request.options_json,
            request.sample_id,
            request.max_side,
        )
        return pb.ReadSampleResponse(image=image, sample_json=dump(sample))
