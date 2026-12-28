import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const createEnvironmentTask = 'notebook.create_env';

/// What notebooks need from the worker, so tests can fake it.
abstract interface class NotebookBackend {
  bool get ready;

  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir,
    Map<String, String> environment,
  });

  /// What the cell prints and shows, ending with `done`. Cancelling the
  /// listener interrupts the cell.
  Stream<CellEvent> execute(String notebook, String code);

  Future<KernelState> interrupt(String notebook);
  Future<KernelState> restart(String notebook);
  Future<KernelState> stop(String notebook);
  Future<KernelState> state(String notebook);

  /// Makes a Python environment for notebooks and follows the task.
  Stream<TaskUpdate> createEnvironment(
    String taskId,
    String folder,
    List<String> packages,
  );

  Future<void> cancelTask(String taskId);
}

class WorkerNotebookBackend implements NotebookBackend {
  WorkerNotebookBackend(this.worker);

  final WorkerManager worker;

  @override
  bool get ready => worker.state == WorkerState.ready;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Start the Python worker, then retry.',
        component: 'notebooks',
        recoverable: true,
      ));

  @override
  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir = '',
    Map<String, String> environment = const {},
  }) => _client.startKernel(
    notebook,
    python: python,
    workingDir: workingDir,
    environment: environment,
  );

  @override
  Stream<CellEvent> execute(String notebook, String code) =>
      _client.execute(notebook, code);

  @override
  Future<KernelState> interrupt(String notebook) =>
      _client.interruptKernel(notebook);

  @override
  Future<KernelState> restart(String notebook) =>
      _client.restartKernel(notebook);

  @override
  Future<KernelState> stop(String notebook) => _client.stopKernel(notebook);

  @override
  Future<KernelState> state(String notebook) => _client.kernelState(notebook);

  @override
  Stream<TaskUpdate> createEnvironment(
    String taskId,
    String folder,
    List<String> packages,
  ) async* {
    final client = _client;
    await client.startTask(taskId, createEnvironmentTask, {
      'dir': folder,
      'packages': packages,
    });
    yield* client.taskEvents(taskId);
  }

  @override
  Future<void> cancelTask(String taskId) async => _client.cancelTask(taskId);
}
