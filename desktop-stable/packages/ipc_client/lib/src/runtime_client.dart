import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'benchmark_models.dart';
import 'host_client.dart';
import 'host_support.dart';
import 'llm_models.dart';
import 'playground_models.dart';
import 'tensor_models.dart';

/// A model format as the runtime describes it.
class FormatDescription {
  const FormatDescription({
    required this.id,
    required this.displayName,
    required this.extensions,
    required this.artifactKind,
    required this.canRun,
  });

  final String id;
  final String displayName;

  /// Lowercase, with the dot.
  final List<String> extensions;
  final String artifactKind;
  final bool canRun;
}

class WorkerInfo {
  const WorkerInfo({
    required this.workerVersion,
    required this.pythonVersion,
    required this.pythonExecutable,
    required this.supportedFormats,
    required this.supportedOperations,
    required this.frameworks,
    this.formats = const [],
  });

  final String workerVersion;
  final String pythonVersion;
  final String pythonExecutable;
  final List<String> supportedFormats;
  final List<String> supportedOperations;
  final List<String> frameworks;
  final List<FormatDescription> formats;

  /// Whether the services run as the runtime's native executable (a release), not as Python running its source.
  bool get isNative => pythonExecutable
      .split(RegExp(r'[\\/]'))
      .last
      .startsWith('mlstudio-service');
}

/// What the worker found in a model file without building the graph.
class ArtifactInspection {
  const ArtifactInspection({
    required this.format,
    required this.artifactKind,
    required this.modelName,
    required this.framework,
    required this.frameworkVersion,
    required this.supportLevel,
    required this.warnings,
    required this.sizeBytes,
    required this.nodeCount,
  });

  final String format;
  final String artifactKind;
  final String modelName;
  final String? framework;
  final String? frameworkVersion;
  final String supportLevel;
  final List<String> warnings;
  final int sizeBytes;
  final int nodeCount;
}

/// Either a status change or a progress value.
class TaskUpdate {
  const TaskUpdate({
    this.status,
    this.progress,
    this.error,
    this.output,
    this.metrics,
    this.log,
    this.details,
    this.runDir,
  });

  final TaskStatus? status;
  final double? progress;
  final String? error;

  /// The file a finished task made.
  final String? output;

  /// One row of numbers a task reports as it goes (an epoch of training).
  final Map<String, Object?>? metrics;

  /// A line of text a task reports as it goes.
  final String? log;

  /// What a finished task reports besides its file (the best epoch, ...).
  final Map<String, Object?>? details;

  /// The folder the host keeps the run in, said once.
  final String? runDir;
}

/// What the Python runtime can do for the project in front, through the host
/// (`crates/studio-host`): the same questions the app always asked of it,
/// answered by the host's sandboxed services. Nothing here speaks to Python.
class RuntimeClient {
  RuntimeClient(this._host, this._projects);

  final HostClient _host;
  final HostProjects _projects;

  /// The project the user is working in. Inspecting, running models, datasets
  /// and the camera use that project's services.
  String? get project => _projects.current;
  set project(String? root) => _projects.current = root;

  /// Runs [call] for the project in front, with [path] (if it is outside the
  /// project) allowed: the person chose it in the app, which is the host's
  /// condition for reading it.
  Future<T> _on<T>(
    String component,
    String? path,
    Future<T> Function(String projectId) call,
  ) async {
    try {
      final id = await _projects.currentId();
      if (path != null) await _projects.allow(id, path);
      return await call(id);
    } on Object catch (error) {
      throw appErrorOf(error, component: component);
    }
  }

  static T _parse<T>(T Function() parse, String what) {
    try {
      return parse();
    } on FormatException catch (error) {
      throw AppError(
        ErrorCode.internalError,
        'The runtime sent a $what this version of ML Studio cannot read.',
        component: 'ipc',
        details: error.message,
      );
    }
  }

  /// Fails with [ErrorCode.taskCancelled] when [cancelWhen] completes first.
  /// The host goes on with what it started; its answer is dropped.
  static Future<T> _unlessCancelled<T>(
    Future<T> work,
    Future<void>? cancelWhen,
    String what,
    String component,
  ) {
    if (cancelWhen == null) return work;
    final done = Completer<T>();
    work.then(
      (value) {
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) done.completeError(error, stack);
      },
    );
    cancelWhen.then((_) {
      if (!done.isCompleted) {
        done.completeError(
          AppError(
            ErrorCode.taskCancelled,
            'The $what was cancelled.',
            component: component,
          ),
        );
      }
    });
    return done.future;
  }

  /// What the runtime offers, asked of the app's own service (no project).
  Future<WorkerInfo> describe() async {
    try {
      final r = await _host.call('runtime_info', {
        'projectId': null,
      }) as Map<String, dynamic>;
      if (r['ready'] != true) {
        throw AppError(
          ErrorCode.dependencyMissing,
          'The Python runtime is not ready.',
          component: 'worker',
          recoverable: true,
        );
      }
      List<String> strings(Object? v) => [
        for (final s in (v as List? ?? const [])) '$s',
      ];
      return WorkerInfo(
        workerVersion: '${r['workerVersion']}',
        pythonVersion: '${r['pythonVersion']}',
        pythonExecutable: '${r['pythonExecutable']}',
        supportedFormats: strings(r['supportedFormats']),
        supportedOperations: strings(r['supportedOperations']),
        frameworks: strings(r['frameworks']),
        formats: [
          for (final f in (r['formats'] as List? ?? const []))
            FormatDescription(
              id: '${(f as Map)['id']}',
              displayName: '${f['displayName']}',
              extensions: strings(f['extensions']),
              artifactKind: '${f['artifactKind']}',
              canRun: f['canRun'] == true,
            ),
        ],
      );
    } on Object catch (error) {
      throw appErrorOf(error, component: 'worker');
    }
  }

  /// Stops the services of the project in front (and the app's own), so each
  /// starts again when next used.
  Future<void> restartServices() async {
    try {
      await _host.call('runtime_restart', {'projectId': null});
      final root = _projects.current;
      if (root != null) {
        await _host.call('runtime_restart', {
          'projectId': await _projects.idOf(root),
        });
      }
    } on Object catch (error) {
      throw appErrorOf(error, component: 'worker');
    }
  }

  Future<ArtifactInspection> inspectArtifact(String path) => _on(
    'models',
    path,
    (id) async {
      final r = await _host.call('inspect_artifact', {
        'projectId': id,
        'path': path,
      }) as Map<String, dynamic>;
      String? text(Object? v) => (v is String && v.isNotEmpty) ? v : null;
      return ArtifactInspection(
        format: '${r['format']}',
        artifactKind: '${r['artifactKind']}',
        modelName: '${r['modelName']}',
        framework: text(r['framework']),
        frameworkVersion: text(r['frameworkVersion']),
        supportLevel: '${r['supportLevel']}',
        warnings: [for (final w in (r['warnings'] as List? ?? const [])) '$w'],
        sizeBytes: (r['sizeBytes'] as num?)?.toInt() ?? 0,
        nodeCount: (r['nodeCount'] as num?)?.toInt() ?? 0,
      );
    },
  );

  /// The model IR as UTF-8 JSON.
  Future<Uint8List> getGraph(String path) => _on('models', path, (id) async {
    final r = await _host.call('model_graph', {
      'projectId': id,
      'path': path,
    }) as Map<String, dynamic>;
    return Uint8List.fromList(utf8.encode('${r['json']}'));
  });

  /// A bounded window of a stored tensor. Empty [starts] and [lengths] mean
  /// the first elements in row-major order, up to the limit.
  Future<TensorSlice> readTensorSlice(
    String path,
    String tensorName, {
    List<int> starts = const [],
    List<int> lengths = const [],
  }) => _on('tensors', path, (id) async {
    final r = await _host.call('tensor_slice', {
      'projectId': id,
      'path': path,
      'tensorName': tensorName,
      'starts': starts,
      'lengths': lengths,
    }) as Map<String, dynamic>;
    return _parse(
      () => TensorSlice.parse(
        dtype: '${r['dtype']}',
        shape: [for (final d in (r['shape'] as List)) (d as num).toInt()],
        valuesJson: '${r['valuesJson']}',
        exact: r['exact'] == true,
        note: '${r['note'] ?? ''}',
      ),
      'tensor slice',
    );
  });

  /// Value statistics of a stored tensor. When [cancelWhen] completes first
  /// this throws an [AppError] with [ErrorCode.taskCancelled].
  Future<TensorStatsResult> getTensorStats(
    String path,
    String tensorName, {
    Future<void>? cancelWhen,
  }) => _unlessCancelled(
    _on('tensors', path, (id) async {
      final r = await _host.call('tensor_stats', {
        'projectId': id,
        'path': path,
        'tensorName': tensorName,
      }) as Map<String, dynamic>;
      return _parse(
        () => TensorStatsResult.parse('${r['json']}'),
        'statistics report',
      );
    }),
    cancelWhen,
    'calculation',
    'tensors',
  );

  /// The model's signature, for the playground. Runs nothing.
  Future<ModelSignature> describeModel(String path) =>
      _on('playground', path, (id) async {
        final r = await _host.call('model_describe', {
          'projectId': id,
          'path': path,
        }) as Map<String, dynamic>;
        return _parse(() => ModelSignature.parse('${r['json']}'), 'signature');
      });

  /// One inference. [mode] is `image`, `text` or `tensors`; [image] holds the
  /// encoded picture for image mode. When [cancelWhen] completes first this
  /// throws an [AppError] with [ErrorCode.taskCancelled].
  Future<InferenceResult> runInference(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  }) => _unlessCancelled(
    _on('playground', path, (id) async {
      final r = await _host.call('model_infer', {
        'projectId': id,
        'path': path,
        'mode': mode,
        'optionsJson': jsonEncode(options),
        'imageBase64': image == null ? null : base64Encode(image),
        'provider': provider,
      }) as Map<String, dynamic>;
      return _parse(() => InferenceResult.parse('${r['json']}'), 'result');
    }),
    cancelWhen,
    'run',
    'playground',
  );

  /// The cameras the runtime can open, or the reason it cannot.
  Future<CameraList> listCameras() => _on('playground', null, (id) async {
    final r = await _host.call('camera_list', {
      'projectId': id,
    }) as Map<String, dynamic>;
    return CameraList(
      cameras: [
        for (final c in (r['cameras'] as List? ?? const []))
          CameraDevice(
            index: ((c as Map)['index'] as num).toInt(),
            name: '${c['name']}',
          ),
      ],
      problem: '${r['problem'] ?? ''}',
    );
  });

  /// Runs [command] with a channel and yields what it sends; the stream ends
  /// when the command does, and cancelling the listener closes the channel
  /// (which tells the host to stop).
  Stream<Object?> _channel(
    String component,
    String? path,
    String command,
    Map<String, Object?> Function(String projectId) args,
  ) {
    HostChannelCall? call;
    final out = StreamController<Object?>();
    out.onListen = () async {
      try {
        final id = await _projects.currentId();
        if (path != null) await _projects.allow(id, path);
        final opened = call = _host.openChannel(command, args(id));
        opened.items.listen((item) {
          if (!out.isClosed) out.add(item);
        });
        await opened.result;
      } on Object catch (error) {
        if (!out.isClosed) {
          out.addError(appErrorOf(error, component: component));
        }
      } finally {
        call?.close();
        await out.close();
      }
    };
    out.onCancel = () => call?.close();
    return out.stream;
  }

  /// Live frames and predictions. The stream ends when the subscription is
  /// cancelled, and that releases the camera.
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  }) =>
      _channel(
        'playground',
        path,
        'camera_stream',
        (id) => {
          'projectId': id,
          'path': path,
          'cameraIndex': cameraIndex,
          'optionsJson': jsonEncode(options),
          'provider': provider,
          'maxFps': maxFps,
        },
      ).map((item) {
        final f = (item as Map).cast<String, Object?>();
        return CameraFrameResult.fromParts(
          jpeg: base64Decode('${f['jpegBase64']}'),
          resultJson: '${f['resultJson']}',
          timestampMs: (f['timestampMs'] as num).toInt(),
          error: '${f['error'] ?? ''}',
        );
      });

  /// The same run repeated and timed: progress as it goes, then the summary.
  /// Cancelling the listener stops it, and no summary comes. [mode] is `image`, `text` or
  /// `tensors`. A count of 0 means the runtime's default.
  Stream<BenchmarkEvent> benchmark(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    int warmup = 0,
    int iterations = 0,
    double maxSeconds = 0,
  }) => _channel(
    'playground',
    path,
    'benchmark_run',
    (id) => {
      'projectId': id,
      'path': path,
      'mode': mode,
      'optionsJson': jsonEncode(options),
      'imageBase64': image == null ? null : base64Encode(image),
      'provider': provider,
      'warmup': warmup,
      'iterations': iterations,
      'maxSeconds': maxSeconds,
    },
  ).map((item) => BenchmarkEvent.parse('$item'));

  /// A model's answer, piece by piece. The stream ends with the stats; when
  /// the listener cancels, the model is stopped.
  Stream<GenerationEvent> generate(String path, Map<String, Object?> request) =>
      _channel(
        'chat',
        path,
        'llm_generate',
        (id) => {
          'projectId': id,
          'path': path,
          'requestJson': jsonEncode(request),
        },
      ).map((item) => GenerationEvent.parse('$item'));

  /// The runtime's diagnostics task: [steps] waits of [stepSeconds] that report
  /// progress, to show that tasks start, report and stop. Cancelling the
  /// listener cancels the task.
  Stream<TaskUpdate> selfTest({int steps = 25, double stepSeconds = 0.2}) =>
      _channel(
        'tasks',
        null,
        'runtime_self_test',
        (_) => {'steps': steps, 'stepSeconds': stepSeconds},
      ).map((item) {
        final e = (item as Map).cast<String, Object?>();
        return TaskUpdate(
          status: e['status'] == null
              ? null
              : TaskStatus.values.byName('${e['status']}'),
          progress: (e['progress'] as num?)?.toDouble(),
          error: e['error'] as String?,
        );
      });

  /// Nothing to close: the host belongs to the app.
  Future<void> close() async {}
}
