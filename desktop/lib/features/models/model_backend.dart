import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../core/persistence/sqlite_repositories.dart' show newId;
import 'tensors/tensor_data_source.dart';

/// What the models feature needs from the worker, so tests can fake it.
abstract class ModelBackend {
  bool get ready;

  /// Null while no worker is running.
  List<String>? get supportedFormats;
  List<String>? get supportedOperations;

  Future<ArtifactInspection> inspect(String path);
  Future<Uint8List> getGraph(String path);
  TensorDataSource tensors(String path);

  /// Converts a pickled model to ONNX in [outputDir] and returns the new file.
  /// This runs the code inside [source]: call it only with the user's consent.
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    List<int>? inputShape,
    Future<void>? cancelWhen,
  });
}

class WorkerModelBackend implements ModelBackend {
  WorkerModelBackend(this.worker);

  final WorkerManager worker;

  @override
  bool get ready => worker.state == WorkerState.ready;

  @override
  List<String>? get supportedFormats =>
      ready ? worker.info?.supportedFormats : null;

  @override
  List<String>? get supportedOperations =>
      ready ? worker.info?.supportedOperations : null;

  RuntimeClient _client(String message) =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        message,
        component: 'models',
        recoverable: true,
      ));

  @override
  Future<ArtifactInspection> inspect(String path) async =>
      _client('The Python worker is not ready.').inspectArtifact(path);

  @override
  Future<Uint8List> getGraph(String path) async =>
      _client('Start the Python worker, then retry.').getGraph(path);

  @override
  TensorDataSource tensors(String path) => WorkerTensorSource(worker, path);

  @override
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    List<int>? inputShape,
    Future<void>? cancelWhen,
  }) async {
    final client = _client('Start the Python worker, then retry.');
    final id = newId();
    await client.startTask(id, 'convert.pytorch_to_onnx', {
      'source': source,
      'output_dir': outputDir,
      'input_shape': ?inputShape,
      'allow_code_execution': true,
    });
    var finished = false;
    cancelWhen?.then((_) async {
      if (!finished) await client.cancelTask(id).catchError((_) => false);
    });
    try {
      await for (final update in client.taskEvents(id)) {
        if (update.output case final output?) return output;
        if (update.status == TaskStatus.failed ||
            update.status == TaskStatus.cancelled) {
          throw AppError(
            ErrorCode.internalError,
            update.error ?? 'The conversion was cancelled.',
            component: 'models',
          );
        }
      }
    } finally {
      finished = true;
    }
    throw AppError(
      ErrorCode.workerDisconnected,
      'The worker stopped before the conversion finished.',
      component: 'models',
      recoverable: true,
    );
  }
}
