import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const envSync = 'project_env.sync';
const envAdd = 'project_env.add';
const envRemove = 'project_env.remove';
const envList = 'project_env.list';
const envSearch = 'project_env.search';

/// What the package manager needs from the worker, so tests can fake it.
abstract interface class PackagesBackend {
  bool get ready;

  /// Starts the task and follows it until it finishes.
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  );

  Future<void> cancel(String taskId);
}

class WorkerPackagesBackend implements PackagesBackend {
  WorkerPackagesBackend(this.worker);

  final WorkerManager worker;

  @override
  bool get ready => worker.state == WorkerState.ready;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Start the Python worker, then retry.',
        component: 'packages',
        recoverable: true,
      ));

  @override
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  ) async* {
    final client = _client;
    await client.startTask(taskId, type, configuration);
    yield* client.taskEvents(taskId);
  }

  @override
  Future<void> cancel(String taskId) async => _client.cancelTask(taskId);
}
