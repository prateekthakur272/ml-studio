import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../core/log.dart';
import '../../core/persistence/sqlite_repositories.dart' show newId;

const selfTestType = 'diagnostics.self_test';

/// Runs tasks on the worker and persists every status transition.
class TasksController extends ChangeNotifier {
  TasksController(this._repository, this.worker, this._log) {
    _subscription = worker.changes.listen((_) => notifyListeners());
  }

  final TaskRepository _repository;
  final WorkerManager worker;
  final LogStore _log;
  late final StreamSubscription<WorkerState> _subscription;

  /// Newest first.
  List<TaskRecord> tasks = [];
  final _cancelRequested = <String>{};

  bool hasUnfinished(String projectId) =>
      tasks.any((t) => t.projectId == projectId && !t.status.isTerminal);

  /// Whose history is loaded: the app's (null) and each opened project's.
  final _loaded = <String?>{};

  /// Marks tasks left over from an earlier session, then loads history. A
  /// project's own are loaded when it is opened.
  Future<void> load({String? projectId}) async {
    if (!_loaded.add(projectId)) return;
    final interrupted = await _repository.interruptUnfinished(
      projectId: projectId,
    );
    if (interrupted > 0) {
      _log.record(
        'warning',
        'tasks',
        'TASK_INTERRUPTED',
        '$interrupted unfinished task(s) from an earlier session',
      );
    }
    await refresh();
  }

  Future<void> refresh() async {
    final stored = [
      for (final id in _loaded) ...await _repository.recent(projectId: id),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final live = {for (final task in tasks) task.id: task};
    tasks = [
      for (final task in stored)
        task.status.isTerminal ? task : live[task.id] ?? task,
    ];
    notifyListeners();
  }

  /// Completes when the task has reached a terminal state.
  Future<void> runSelfTest({
    String? projectId,
    int steps = 25,
    double stepSeconds = 0.2,
  }) async {
    final client = worker.client;
    if (client == null) return;
    final now = DateTime.now().toUtc();
    var task = TaskRecord(
      id: newId(),
      projectId: projectId,
      taskType: selfTestType,
      status: TaskStatus.created,
      createdAt: now,
      updatedAt: now,
    );
    tasks = [task, ...tasks];

    Future<void> move(TaskStatus next, {AppError? error}) async {
      if (task.status == next) return;
      task = task.transition(
        next,
        at: DateTime.now().toUtc(),
        workerId: '${worker.processId ?? ''}',
        errorJson: error == null ? null : jsonEncode(error.toJson()),
      );
      _replace(task);
      _log.record(
        error == null ? 'info' : 'error',
        'tasks',
        error?.code.wireName ?? 'TASK_${next.name.toUpperCase()}',
        error?.details ?? next.name,
        taskId: task.id,
      );
      await _repository.save(task);
    }

    try {
      await _repository.save(task);
      await move(TaskStatus.queued);
      await move(TaskStatus.starting);
      // Leaving the stream early is what cancels the task in the runtime.
      await for (final update
          in client
              .selfTest(steps: steps, stepSeconds: stepSeconds)
              .takeWhile((_) => !_cancelRequested.contains(task.id))) {
        final status = update.status;
        if (status != null) {
          await move(
            status,
            error: status == TaskStatus.failed
                ? AppError(
                    ErrorCode.internalError,
                    update.error ?? 'The task failed.',
                    component: 'worker',
                    taskId: task.id,
                  )
                : null,
          );
        }
        final progress = update.progress;
        if (progress != null) {
          task = task.withProgress(progress);
          _replace(task);
        }
      }
      if (_cancelRequested.remove(task.id) && !task.status.isTerminal) {
        if (task.status.canTransitionTo(TaskStatus.cancelling)) {
          await move(TaskStatus.cancelling);
        }
        if (task.status.canTransitionTo(TaskStatus.cancelled)) {
          await move(TaskStatus.cancelled);
        }
      }
      if (!task.status.isTerminal) {
        throw AppError(
          ErrorCode.workerDisconnected,
          'The worker stopped reporting before the task finished.',
          component: 'tasks',
          taskId: task.id,
        );
      }
    } on AppError catch (error) {
      // A lost worker interrupts a task; anything else fails it.
      final next = error.code == ErrorCode.workerDisconnected
          ? TaskStatus.interrupted
          : TaskStatus.failed;
      if (task.status.canTransitionTo(next)) await move(next, error: error);
    }
  }

  /// The worker's events drive the resulting state changes.
  Future<void> cancel(String taskId) async {
    try {
      // The next thing the task reports ends the wait, which cancels it.
      _cancelRequested.add(taskId);
    } on AppError catch (error) {
      _log.record(
        'error',
        'tasks',
        error.code.wireName,
        '${error.diagnosticId} ${error.details}',
        taskId: taskId,
      );
    }
  }

  void _replace(TaskRecord task) {
    tasks = [for (final other in tasks) other.id == task.id ? task : other];
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
