import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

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
}
