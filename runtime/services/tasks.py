"""In-memory task execution with replayable events."""

import json
import threading
import time
from collections.abc import Callable, Iterator

from adapters.base.errors import AdapterError
from services import (
    conversion,
    evaluation_run,
    pickle_loader,
    requirements,
    training,
)
from services.log import log

SELF_TEST = "diagnostics.self_test"
TERMINAL = {"completed", "cancelled", "failed"}
MAX_ACTIVE = 4
MAX_RETAINED = 100

Event = tuple[str, int, bytes]  # type, unix ms, JSON payload


class TaskError(Exception):
    def __init__(self, reason: str, message: str):
        super().__init__(message)
        self.reason = reason  # invalid | exists | exhausted | unknown


class Task:
    def __init__(self, task_id: str):
        self.task_id = task_id
        self.status = "running"
        self.events: list[Event] = []
        self.cancel_requested = threading.Event()
        self.changed = threading.Condition()
        self.thread: threading.Thread | None = None
        # Extra facts a finished task reports with its status.
        self.result: dict = {}

    def _emit(self, event_type: str, payload: dict) -> None:
        # Caller holds self.changed.
        stamp = int(time.time() * 1000)
        self.events.append((event_type, stamp, json.dumps(payload).encode()))
        self.changed.notify_all()

    def set_status(self, status: str, **extra) -> None:
        with self.changed:
            if self.status in TERMINAL:
                return
            self.status = status
            self._emit("status", {"status": status, **extra})

    def record(self, event_type: str, payload: dict) -> None:
        """An event of any kind: metrics, log lines..."""
        with self.changed:
            self._emit(event_type, payload)

    def progress(self, value: float) -> None:
        with self.changed:
            self._emit("progress", {"progress": value})


def _self_test(config: dict) -> Callable[[Task], None]:
    steps = config.get("steps", 20)
    step_seconds = config.get("step_seconds", 0.2)
    if type(steps) is not int or not 1 <= steps <= 1000:
        raise TaskError("invalid", "steps must be an integer from 1 to 1000")
    if type(step_seconds) not in (int, float) or not 0 <= step_seconds <= 5:
        raise TaskError("invalid", "step_seconds must be from 0 to 5")

    def run(task: Task) -> None:
        for step in range(steps):
            if task.cancel_requested.wait(step_seconds):
                task.set_status("cancelled")
                return
            task.progress((step + 1) / steps)
        task.set_status("completed")

    return run


def _conversion(config: dict) -> Callable[[Task], None]:
    try:
        source, output_dir, shape, project = conversion.request(config)
    except ValueError as error:
        raise TaskError("invalid", str(error)) from error

    def run(task: Task) -> None:
        try:
            output = conversion.convert(
                source, output_dir, task.cancel_requested, shape, project, config.get("python")
            )
        except conversion.ConversionError as error:
            log("warning", "INVALID_REQUEST", "conversion failed", task.task_id)
            task.set_status("failed", error=str(error))
            return
        if output is None:
            task.set_status("cancelled")
        else:
            task.set_status("completed", output=str(output))

    return run


def _weights_conversion(config: dict) -> Callable[[Task], None]:
    try:
        values = conversion.request_weights(config)
    except ValueError as error:
        raise TaskError("invalid", str(error)) from error

    def run(task: Task) -> None:
        try:
            output = conversion.convert_weights(values, task.cancel_requested)
        except conversion.ConversionError as error:
            log("warning", "INVALID_REQUEST", "weights conversion failed", task.task_id)
            task.set_status("failed", error=str(error))
            return
        if output is None:
            task.set_status("cancelled")
        else:
            task.set_status("completed", output=str(output))

    return run


def _evaluation(config: dict) -> Callable[[Task], None]:
    try:
        checked = evaluation_run.request(config)
    except (AdapterError, ValueError) as error:
        raise TaskError("invalid", str(error)) from error

    def run(task: Task) -> None:
        try:
            output = evaluation_run.run(checked, task.progress, task.cancel_requested)
        except evaluation_run.EvaluationError as error:
            log("warning", "INVALID_REQUEST", "evaluation failed", task.task_id)
            task.set_status("failed", error=str(error))
            return
        if output is None:
            task.set_status("cancelled")
        else:
            task.set_status("completed", output=str(output))

    return run


def _training(config: dict) -> Callable[[Task], None]:
    try:
        checked = training.request(config)
    except ValueError as error:
        raise TaskError("invalid", str(error)) from error

    def run(task: Task) -> None:
        try:
            output = training.train(checked, task)
        except (training.TrainingError, AdapterError) as error:
            log("warning", "INVALID_REQUEST", "training failed", task.task_id)
            task.set_status("failed", error=str(error))
            return
        if output is None:
            task.set_status("cancelled")
        else:
            task.set_status("completed", output=str(output), **task.result)

    return run


def _pickle_load(config: dict) -> Callable[[Task], None]:
    try:
        source, output_dir, project = pickle_loader.request(config)
    except ValueError as error:
        raise TaskError("invalid", str(error)) from error

    def run(task: Task) -> None:
        try:
            output = pickle_loader.load(
                source, output_dir, task.cancel_requested, project, config.get("python")
            )
        except pickle_loader.LoadError as error:
            log("warning", "INVALID_REQUEST", "loading a pickled file failed", task.task_id)
            task.set_status("failed", error=str(error))
            return
        if output is None:
            task.set_status("cancelled")
        else:
            task.set_status("completed", output=str(output))

    return run


TASK_TYPES = {
    pickle_loader.TASK_TYPE: _pickle_load,
    training.TASK_TYPE: _training,
    SELF_TEST: _self_test,
    conversion.TASK_TYPE: _conversion,
    conversion.WEIGHTS_TASK_TYPE: _weights_conversion,
    evaluation_run.TASK_TYPE: _evaluation,
}


def requirements_of(task_type: str, configuration_json: bytes) -> list[str]:
    """The packages the task would import on the project's Python (none for the app's own tasks)."""
    if task_type not in TASK_TYPES:
        raise TaskError("invalid", f"unsupported task type: {task_type}")
    try:
        config = json.loads(configuration_json or b"{}")
    except ValueError as error:
        raise TaskError("invalid", "configuration_json is not valid JSON") from error
    if not isinstance(config, dict):
        raise TaskError("invalid", "configuration must be a JSON object")
    return requirements.packages(task_type, config)


class TaskManager:
    def __init__(self):
        self._tasks: dict[str, Task] = {}
        self._lock = threading.Lock()

    def start(self, task_id: str, task_type: str, configuration_json: bytes) -> Task:
        if not task_id:
            raise TaskError("invalid", "task_id is required")
        if task_type not in TASK_TYPES:
            raise TaskError("invalid", f"unsupported task type: {task_type}")
        try:
            config = json.loads(configuration_json or b"{}")
        except ValueError as error:
            raise TaskError("invalid", "configuration_json is not valid JSON") from error
        if not isinstance(config, dict):
            raise TaskError("invalid", "configuration must be a JSON object")
        run = TASK_TYPES[task_type](config)

        with self._lock:
            if task_id in self._tasks:
                raise TaskError("exists", "task_id already used")
            active = sum(1 for t in self._tasks.values() if t.status not in TERMINAL)
            if active >= MAX_ACTIVE:
                raise TaskError("exhausted", "too many active tasks")
            self._prune()
            task = self._tasks[task_id] = Task(task_id)
        with task.changed:
            task._emit("status", {"status": "running"})
        task.thread = threading.Thread(target=self._guard, args=(task, run), daemon=True)
        task.thread.start()
        return task

    def _prune(self) -> None:
        finished = [i for i, t in self._tasks.items() if t.status in TERMINAL]
        for task_id in finished[: max(0, len(self._tasks) - MAX_RETAINED + 1)]:
            del self._tasks[task_id]

    @staticmethod
    def _guard(task: Task, run: Callable[[Task], None]) -> None:
        try:
            run(task)
        except MemoryError:
            log("error", "RESOURCE_EXHAUSTED", "out of memory", task.task_id)
            task.set_status("failed", error="The task ran out of memory.")
        except Exception as error:  # reported to the client, never swallowed
            log("error", "INTERNAL_ERROR", f"{type(error).__name__}: {error}", task.task_id)
            task.set_status("failed", error="The task failed inside the worker.")

    def cancel(self, task_id: str) -> bool:
        """Idempotent. Returns False only for unknown tasks."""
        task = self._tasks.get(task_id)
        if task is None:
            return False
        with task.changed:
            if task.status == "running":
                task.set_status("cancelling")
                task.cancel_requested.set()
        return True

    def cancel_all(self) -> None:
        for task_id in list(self._tasks):
            self.cancel(task_id)
        # A conversion has a child process to end before this one exits.
        for task in list(self._tasks.values()):
            if task.thread is not None:
                task.thread.join(timeout=2)

    def events(self, task_id: str, is_active: Callable[[], bool]) -> Iterator[Event]:
        task = self._tasks.get(task_id)
        if task is None:
            raise TaskError("unknown", "unknown task_id")
        index = 0
        while is_active():
            with task.changed:
                if index >= len(task.events):
                    if task.status in TERMINAL:
                        return
                    task.changed.wait(0.2)
                pending = task.events[index:]
            index += len(pending)
            yield from pending
