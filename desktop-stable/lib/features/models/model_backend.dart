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

  /// Makes a runnable ONNX model in [outputDir] from a file of weights (a state dict, SafeTensors), by building one
  /// of the structures the app knows (`architecture`, or the first the weights fit exactly) and loading the weights
  /// into it. Only the tensors are read: nothing in the file runs, so this needs no consent.
  Future<String> weightsToOnnx(
    String source,
    String outputDir, {
    required String project,
    String? architecture,
    List<String>? classNames,
    int imageSize = 224,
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

  @override
  Future<ArtifactInspection> inspect(String path) async =>
      (await worker.ensureClient()).inspectArtifact(path);

  @override
  Future<Uint8List> getGraph(String path) async =>
      (await worker.ensureClient()).getGraph(path);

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

  @override
  Future<String> weightsToOnnx(
    String source,
    String outputDir, {
    required String project,
    String? architecture,
    List<String>? classNames,
    int imageSize = 224,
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

  @override
  Future<String> weightsToOnnx(
    String source,
    String outputDir, {
    required String project,
    String? architecture,
    List<String>? classNames,
    int imageSize = 224,
    Future<void>? cancelWhen,
  }) => _makeFile('weights', source, project, {
    'image_size': imageSize,
    'architecture': ?architecture,
    if (classNames != null && classNames.isNotEmpty) 'class_names': classNames,
  }, cancelWhen);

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
          'config': {
            'source': source,
            if (kind != 'weights') 'consent': true,
            ...more,
          },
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
