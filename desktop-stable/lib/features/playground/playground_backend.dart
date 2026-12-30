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

  /// The same run repeated and timed: progress, then the summary. Cancelling
  /// the subscription stops it (and discards what it was measuring).
  Stream<BenchmarkEvent> benchmark(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    int warmup = 0,
    int iterations = 0,
    double maxSeconds = 0,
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

  Future<RuntimeClient> _client({String? operation}) async {
    final client = await worker.ensureClient();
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
  Future<ModelSignature> describe(String path) async =>
      (await _client(operation: 'inference.run')).describeModel(path);

  @override
  Future<InferenceResult> run(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  }) async => (await _client(operation: 'inference.run')).runInference(
    path,
    mode,
    options,
    image: image,
    provider: provider,
    cancelWhen: cancelWhen,
  );

  @override
  Stream<BenchmarkEvent> benchmark(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    int warmup = 0,
    int iterations = 0,
    double maxSeconds = 0,
  }) => Stream.fromFuture(_client(operation: 'inference.run')).asyncExpand(
    (client) => client.benchmark(
      path,
      mode,
      options,
      image: image,
      provider: provider,
      warmup: warmup,
      iterations: iterations,
      maxSeconds: maxSeconds,
    ),
  );

  @override
  Future<CameraList> listCameras() async => (await _client()).listCameras();

  @override
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  }) => Stream.fromFuture(_client(operation: 'inference.run')).asyncExpand(
    (client) => client.streamCamera(
      path,
      cameraIndex,
      options,
      provider: provider,
      maxFps: maxFps,
    ),
  );
}
