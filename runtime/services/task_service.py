"""TaskService: long-running work with progress and cancellation."""

import grpc
from mlstudio.runtime.v1 import tasks_pb2 as pb
from mlstudio.runtime.v1 import tasks_pb2_grpc as pb_grpc

from services.tasks import TaskError, TaskManager

_STATUS = {
    "invalid": grpc.StatusCode.INVALID_ARGUMENT,
    "exists": grpc.StatusCode.ALREADY_EXISTS,
    "exhausted": grpc.StatusCode.RESOURCE_EXHAUSTED,
    "unknown": grpc.StatusCode.NOT_FOUND,
}


class Tasks(pb_grpc.TaskServiceServicer):
    def __init__(self, tasks: TaskManager):
        self._tasks = tasks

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
