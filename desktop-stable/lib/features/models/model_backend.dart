import 'dart:async';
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

  /// Loads a pickled file (a PyTorch checkpoint, a scikit-learn pickle) in a
  /// sandbox and returns a new SafeTensors file in [outputDir] with the arrays
  /// and settings in it. This runs the code inside [source]: call it only with
  /// the user's consent.
  Future<String> loadPickled(
    String source,
    String outputDir, {
    required String project,
    Future<void>? cancelWhen,
  });

  /// Converts a pickled model to ONNX in [outputDir] and returns the new file.
  /// This runs the code inside [source]: call it only with the user's consent.
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    required String project,
    List<int>? inputShape,
    Future<void>? cancelWhen,
  });
}

/// Reads model files through the runtime the app shows (formats, inspection, the graph, tensors). Making files from
/// them is [HostModelBackend]'s; this one says it cannot.
class RuntimeModelBackend implements ModelBackend {
  RuntimeModelBackend(this.worker);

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

  static AppError get _needsHost => AppError(
    ErrorCode.dependencyMissing,
    'Converting and loading model files needs the ML Studio host.',
    component: 'models',
    recoverable: true,
  );

  @override
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    required String project,
    List<int>? inputShape,
    Future<void>? cancelWhen,
  }) => Future.error(_needsHost);

  @override
  Future<String> loadPickled(
    String source,
    String outputDir, {
    required String project,
    Future<void>? cancelWhen,
  }) => Future.error(_needsHost);
}

/// Model files through the host: reading them is the runtime client's; converting and loading are runs the host keeps,
/// in the project's sandbox, with the person's consent (the app asks before it calls these).
class HostModelBackend extends RuntimeModelBackend {
  HostModelBackend(super.worker, this.host, this.projects);

  final HostClient host;
  final HostProjects projects;

  @override
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    required String project,
    List<int>? inputShape,
    Future<void>? cancelWhen,
  }) => _makeFile('convert', source, project, {
    'input_shape': ?inputShape,
  }, cancelWhen);

  @override
  Future<String> loadPickled(
    String source,
    String outputDir, {
    required String project,
    Future<void>? cancelWhen,
  }) => _makeFile('load', source, project, const {}, cancelWhen);

  Future<String> _makeFile(
    String kind,
    String source,
    String project,
    Map<String, Object?> more,
    Future<void>? cancelWhen,
  ) async {
    try {
      final projectId = await projects.idOf(project);
      await projects.allow(projectId, source);
      final started = (await host.call('run_start', {
        'start': {
          'projectId': projectId,
          'kind': kind,
          'name': kind,
          'config': {'source': source, 'consent': true, ...more},
        },
      }) as Map).cast<String, Object?>();
      final runId = '${started['id']}';
      var finished = false;
      unawaited(
        cancelWhen?.then((_) async {
          if (!finished) {
            await host
                .call('run_cancel', {'runId': runId})
                .catchError((_) => null);
          }
        }),
      );
      try {
        await for (final update in followRun(host, runId)) {
          if (update.status == TaskStatus.failed ||
              update.status == TaskStatus.cancelled) {
            throw AppError(
              ErrorCode.internalError,
              update.error ??
                  'The ${kind == 'convert' ? 'conversion' : 'loading'} was cancelled.',
              component: 'models',
            );
          }
          if (update.status == TaskStatus.completed && update.output != null) {
            return update.output!;
          }
        }
      } finally {
        finished = true;
      }
      throw AppError(
        ErrorCode.internalError,
        'The run ended without making a file.',
        component: 'models',
      );
    } on Object catch (error) {
      throw appErrorOf(error, component: 'models');
    }
  }
}
