/// Task lifecycle from section 5.3. `interrupted` covers lost workers.
enum TaskStatus {
  created,
  queued,
  rejected,
  starting,
  running,
  cancelling,
  completed,
  cancelled,
  failed,
  interrupted;

  static const _transitions = <TaskStatus, Set<TaskStatus>>{
    created: {queued, interrupted},
    queued: {starting, rejected, interrupted},
    starting: {running, failed, interrupted},
    running: {cancelling, completed, failed, interrupted},
    cancelling: {cancelled, failed, interrupted},
  };

  bool get isTerminal => !_transitions.containsKey(this);

  bool canTransitionTo(TaskStatus next) =>
      _transitions[this]?.contains(next) ?? false;
}

class TaskRecord {
  const TaskRecord({
    required this.id,
    required this.taskType,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.projectId,
    this.workerId,
    this.errorJson,
    this.progress = 0,
  });

  final String id;
  final String? projectId;
  final String taskType;
  final TaskStatus status;
  final String? workerId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? errorJson;

  /// 0..1. Live value only; not persisted.
  final double progress;

  /// Returns the task in [next] state, or throws [StateError] if not allowed.
  TaskRecord transition(
    TaskStatus next, {
    required DateTime at,
    String? workerId,
    String? errorJson,
  }) {
    if (!status.canTransitionTo(next)) {
      throw StateError(
        'Invalid task transition: ${status.name} -> ${next.name}',
      );
    }
    return TaskRecord(
      id: id,
      projectId: projectId,
      taskType: taskType,
      status: next,
      workerId: workerId ?? this.workerId,
      createdAt: createdAt,
      updatedAt: at,
      errorJson: errorJson ?? this.errorJson,
      progress: next == TaskStatus.completed ? 1 : progress,
    );
  }

  TaskRecord withProgress(double value) => TaskRecord(
    id: id,
    projectId: projectId,
    taskType: taskType,
    status: status,
    workerId: workerId,
    createdAt: createdAt,
    updatedAt: updatedAt,
    errorJson: errorJson,
    progress: value.clamp(0, 1),
  );
}
