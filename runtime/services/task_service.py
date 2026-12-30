"""TaskService: long-running work with progress and cancellation."""

import json

import grpc
from mlstudio.runtime.v1 import tasks_pb2 as pb
from mlstudio.runtime.v1 import tasks_pb2_grpc as pb_grpc

from services import task_wire
from services.tasks import TaskError, TaskManager, requirements_of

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
            task_type, config = task_wire.task_of(request.spec)
            task = self._tasks.start(request.task_id, task_type, json.dumps(config).encode())
        except task_wire.WireError as error:
            context.abort(grpc.StatusCode.INVALID_ARGUMENT, str(error))
        except TaskError as error:
            context.abort(_STATUS[error.reason], str(error))
        return pb.StartTaskResponse(task_id=task.task_id, status="running")

    def GetTaskRequirements(self, request, context):
        try:
            task_type, config = task_wire.task_of(request.spec)
            packages = requirements_of(task_type, json.dumps(config).encode())
        except task_wire.WireError as error:
            context.abort(grpc.StatusCode.INVALID_ARGUMENT, str(error))
        except TaskError as error:
            context.abort(_STATUS[error.reason], str(error))
        return pb.TaskRequirementsResponse(packages=packages)

    def CancelTask(self, request, context):
        return pb.CancelTaskResponse(accepted=self._tasks.cancel(request.task_id))

    def StreamTaskEvents(self, request, context):
        try:
            for event_type, stamp, payload in self._tasks.events(
                request.task_id, context.is_active
            ):
                event = task_wire.event_of(request.task_id, event_type, stamp, payload)
                if event is not None:
                    yield event
        except TaskError as error:
            context.abort(_STATUS[error.reason], str(error))
