import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// What notebooks need from the worker, so tests can fake it.
abstract interface class NotebookBackend {
  bool get ready;

  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir,
    Map<String, String> environment,
    Map<String, Object?> sandbox,
  });

  /// What the cell prints and shows, ending with `done`. Cancelling the
  /// listener interrupts the cell.
  Stream<CellEvent> execute(String notebook, String code);

  Future<KernelState> interrupt(String notebook);
  Future<KernelState> restart(String notebook, {Map<String, Object?> sandbox});
  Future<KernelState> stop(String notebook);
  Future<KernelState> state(String notebook);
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
    Map<String, Object?> sandbox = const {},
  }) => _client.startKernel(
    notebook,
    python: python,
    workingDir: workingDir,
    environment: environment,
    sandbox: sandbox,
  );

  @override
  Stream<CellEvent> execute(String notebook, String code) =>
      _client.execute(notebook, code);

  @override
  Future<KernelState> interrupt(String notebook) =>
      _client.interruptKernel(notebook);

  @override
  Future<KernelState> restart(
    String notebook, {
    Map<String, Object?> sandbox = const {},
  }) => _client.restartKernel(notebook, sandbox: sandbox);

  @override
  Future<KernelState> stop(String notebook) => _client.stopKernel(notebook);

  @override
  Future<KernelState> state(String notebook) => _client.kernelState(notebook);
}
