import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const trainTask = 'train.classifier';

/// What training needs from the worker, so tests can fake it.
abstract class TrainingBackend {
  bool get ready;

  /// Starts the task and follows it until it finishes.
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration);

  Future<void> cancel(String taskId);
}

class WorkerTrainingBackend implements TrainingBackend {
  WorkerTrainingBackend(this.worker);

  final WorkerManager worker;

  @override
  bool get ready => worker.state == WorkerState.ready;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Start the Python worker, then retry.',
        component: 'training',
        recoverable: true,
      ));

  @override
  Stream<TaskUpdate> run(
    String taskId,
    Map<String, Object?> configuration,
  ) async* {
    final client = _client;
    await client.startTask(taskId, trainTask, configuration);
    yield* client.taskEvents(taskId);
  }

  @override
  Future<void> cancel(String taskId) async => _client.cancelTask(taskId);
}
