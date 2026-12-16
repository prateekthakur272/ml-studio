import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// Bounded, lazy access to the values of one model file's tensors.
abstract class TensorDataSource {
  /// Empty [starts] and [lengths] mean the first elements, up to the limit.
  Future<TensorSlice> readSlice(
    String tensorName, {
    List<int> starts,
    List<int> lengths,
  });

  /// Completing [cancelWhen] stops the calculation; the future then fails with
  /// [ErrorCode.taskCancelled].
  Future<TensorStatsResult> stats(
    String tensorName, {
    Future<void>? cancelWhen,
  });
}

/// Reads through the Python worker.
class WorkerTensorSource implements TensorDataSource {
  WorkerTensorSource(this.worker, this.path);

  final WorkerManager worker;
  final String path;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Start the Python worker, then retry.',
        component: 'tensors',
        recoverable: true,
      ));

  @override
  Future<TensorSlice> readSlice(
    String tensorName, {
    List<int> starts = const [],
    List<int> lengths = const [],
  }) async => _client.readTensorSlice(
    path,
    tensorName,
    starts: starts,
    lengths: lengths,
  );

  @override
  Future<TensorStatsResult> stats(
    String tensorName, {
    Future<void>? cancelWhen,
  }) async => _client.getTensorStats(path, tensorName, cancelWhen: cancelWhen);
}
