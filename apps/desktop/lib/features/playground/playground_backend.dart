import 'dart:async';
import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// What the playground needs from the worker. The real one talks gRPC; tests
/// use [FakePlaygroundBackend].
abstract class PlaygroundBackend {
  Future<ModelSignature> describe(String path);

  /// [mode] is `image`, `text` or `tensors`. When [cancelWhen] completes, the
  /// run should be abandoned (the caller ignores any later answer anyway).
  Future<InferenceResult> run(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  });

  Future<CameraList> listCameras();

  /// Ends when the subscription is cancelled.
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  });
}

/// Talks to the running worker; explains plainly when there is none.
class RuntimeBackend implements PlaygroundBackend {
  RuntimeBackend(this.worker);

  final WorkerManager worker;

  RuntimeClient _client({String? operation}) {
    final client = worker.client;
    if (client == null) {
      throw AppError(
        ErrorCode.workerDisconnected,
        'Models run in the Python worker, and it is stopped. Start it in '
        'Settings, then try again.',
        component: 'playground',
        recoverable: true,
      );
    }
    final operations = worker.info?.supportedOperations;
    if (operation != null &&
        operations != null &&
        !operations.contains(operation)) {
      throw AppError(
        ErrorCode.dependencyMissing,
        switch (operation) {
          'inference.run' =>
            'The worker cannot run models because onnxruntime is not '
                'installed in its Python environment.',
          'inference.camera' =>
            'The worker cannot use cameras because opencv is not installed '
                'in its Python environment.',
          _ => 'The worker does not support this feature.',
        },
        component: 'playground',
        recoverable: true,
      );
    }
    return client;
  }

  @override
  Future<ModelSignature> describe(String path) =>
      _client(operation: 'inference.run').describeModel(path);

  @override
  Future<InferenceResult> run(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  }) => _client(operation: 'inference.run').runInference(
    path,
    mode,
    options,
    image: image,
    provider: provider,
    cancelWhen: cancelWhen,
  );

  @override
  Future<CameraList> listCameras() => _client().listCameras();

  @override
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  }) => _client(operation: 'inference.run').streamCamera(
    path,
    cameraIndex,
    options,
    provider: provider,
    maxFps: maxFps,
  );
}
