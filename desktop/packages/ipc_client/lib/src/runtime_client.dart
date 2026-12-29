import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:grpc/grpc.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'generated/mlstudio/binder/v1/service_manager.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/camera.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/dataset.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/inference.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/inspector.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/notebook.pbgrpc.dart' as pb;
import 'generated/mlstudio/runtime/v1/tasks.pbgrpc.dart' as pb;
import 'dataset_models.dart';
import 'llm_models.dart';
import 'notebook_models.dart';
import 'playground_models.dart';
import 'tensor_models.dart';

const protocolVersion = 2;
const _tokenHeader = 'x-mlstudio-token';

/// Names the project a call is for: its services run on that project's Python.
const projectHeader = 'x-mlstudio-project';

/// Set to `app` to reach the app-wide process even for a project (making the
/// project's own environment cannot use a process that runs on it).
const scopeHeader = 'x-mlstudio-scope';

/// Adds the active project to calls that do not name one themselves.
class _ProjectInterceptor extends ClientInterceptor {
  _ProjectInterceptor(this._active);

  final String? Function() _active;

  CallOptions _with(CallOptions options) {
    final project = _active();
    if (project == null ||
        project.isEmpty ||
        options.metadata.containsKey(projectHeader) ||
        options.metadata[scopeHeader] == 'app') {
      return options;
    }
    return options.mergedWith(CallOptions(metadata: {projectHeader: project}));
  }

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) => invoker(method, request, _with(options));

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) => invoker(method, requests, _with(options));
}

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
}

/// Typed client for one worker. Generated types do not leave this package.
class RuntimeClient {
  RuntimeClient(ClientChannel channel, String token)
    : this._withOptions(channel, _auth(token));

  RuntimeClient._withOptions(this._channel, CallOptions options) {
    final all = [_ProjectInterceptor(() => project)];
    _manager = pb.ServiceManagerClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _inspector = pb.InspectorServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _inference = pb.InferenceServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _camera = pb.CameraServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _datasets = pb.DatasetServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _notebooks = pb.NotebookServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
    _tasks = pb.TaskServiceClient(
      _channel,
      options: options,
      interceptors: all,
    );
  }

  /// The project the user is working in. Inspecting, running models, datasets
  /// and the camera use that project's Python. Notebooks and tasks name their
  /// own project, so they are right even when another is in front.
  String? project;

  static CallOptions _auth(String token) =>
      CallOptions(metadata: {_tokenHeader: token});

  final ClientChannel _channel;
  late final pb.ServiceManagerClient _manager;
  late final pb.InspectorServiceClient _inspector;
  late final pb.InferenceServiceClient _inference;
  late final pb.CameraServiceClient _camera;
  late final pb.DatasetServiceClient _datasets;
  late final pb.NotebookServiceClient _notebooks;
  late final pb.TaskServiceClient _tasks;

  /// Where a task runs, remembered from its start for cancelling and following it.
  final Map<String, Map<String, String>> _taskPlaces = {};

  /// The project folder a notebook belongs to: the nearest folder above it
  /// that has a `.mlstudio` folder.
  static Map<String, String> _placeOfNotebook(String notebook) {
    var folder = Directory(notebook).parent;
    for (var i = 0; i < 12; i++) {
      if (Directory('${folder.path}/.mlstudio').existsSync()) {
        return {projectHeader: folder.path};
      }
      final up = folder.parent;
      if (up.path == folder.path) break;
      folder = up;
    }
    return const {};
  }

  static const _timeout = Duration(seconds: 10);
  static final _random = Random.secure();

  static CallOptions get _deadline => CallOptions(timeout: _timeout);
  static String _requestId() => _random.nextInt(1 << 32).toRadixString(16);

  Future<WorkerInfo> describe() => _guard(() async {
    final health = await _manager.getHealth(
      pb.HealthRequest(requestId: _requestId()),
      options: _deadline,
    );
    if (!health.ready || health.protocolVersion != protocolVersion) {
      throw AppError(
        ErrorCode.dependencyMissing,
        'The worker protocol is not compatible with this application.',
        component: 'ipc',
        details:
            'expected $protocolVersion, worker has ${health.protocolVersion}',
      );
    }
    final capabilities = await _manager.getCapabilities(
      pb.CapabilitiesRequest(requestId: _requestId()),
      options: _deadline,
    );
    return WorkerInfo(
      workerVersion: health.workerVersion,
      pythonVersion: health.pythonVersion,
      pythonExecutable: health.pythonExecutable,
      supportedFormats: List.of(capabilities.supportedFormats),
      supportedOperations: List.of(capabilities.supportedOperations),
      frameworks: List.of(capabilities.frameworks),
      formats: [
        for (final f in capabilities.formats)
          FormatDescription(
            id: f.id,
            displayName: f.displayName,
            extensions: List.of(f.extensions),
            artifactKind: f.artifactKind,
            canRun: f.canRun,
          ),
      ],
    );
  });

  static const _parseTimeout = Duration(minutes: 5);

  Future<ArtifactInspection> inspectArtifact(String path) => _guard(() async {
    final r = await _inspector.inspectArtifact(
      pb.InspectArtifactRequest(requestId: _requestId(), path: path),
      options: CallOptions(timeout: _parseTimeout),
    );
    return ArtifactInspection(
      format: r.format,
      artifactKind: r.artifactKind,
      modelName: r.modelName,
      framework: r.framework.isEmpty ? null : r.framework,
      frameworkVersion: r.frameworkVersion.isEmpty ? null : r.frameworkVersion,
      supportLevel: r.supportLevel,
      warnings: List.of(r.warnings),
      sizeBytes: r.sizeBytes.toInt(),
      nodeCount: r.nodeCount.toInt(),
    );
  });

  /// The model IR as UTF-8 JSON, reassembled from chunks.
  Future<Uint8List> getGraph(String path) => _guard(() async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in _inspector.getGraph(
      pb.GetGraphRequest(requestId: _requestId(), path: path),
      options: CallOptions(timeout: _parseTimeout),
    )) {
      bytes.add(chunk.data);
    }
    return bytes.takeBytes();
  });

  static const _sliceTimeout = Duration(minutes: 2);
  static const _statsTimeout = Duration(minutes: 10);

  /// A bounded window of a stored tensor. Empty [starts] and [lengths] mean
  /// the first elements in row-major order, up to the limit.
  Future<TensorSlice> readTensorSlice(
    String path,
    String tensorName, {
    List<int> starts = const [],
    List<int> lengths = const [],
  }) => _guard(() async {
    final r = await _inspector.readTensorSlice(
      pb.ReadTensorSliceRequest(
        requestId: _requestId(),
        path: path,
        tensorName: tensorName,
        starts: [for (final v in starts) Int64(v)],
        lengths: [for (final v in lengths) Int64(v)],
      ),
      options: CallOptions(timeout: _sliceTimeout),
    );
    return _parse(
      () => TensorSlice.parse(
        dtype: r.dtype,
        shape: [for (final d in r.shape) d.toInt()],
        valuesJson: r.valuesJson,
        exact: r.exact,
        note: r.note,
      ),
      'tensor slice',
    );
  });

  /// Value statistics of a stored tensor. When [cancelWhen] completes first,
  /// the call is cancelled on the wire and this throws an [AppError] with
  /// [ErrorCode.taskCancelled].
  Future<TensorStatsResult> getTensorStats(
    String path,
    String tensorName, {
    Future<void>? cancelWhen,
  }) => _guard(() async {
    final call = _inspector.getTensorStats(
      pb.GetTensorStatsRequest(
        requestId: _requestId(),
        path: path,
        tensorName: tensorName,
      ),
      options: CallOptions(timeout: _statsTimeout),
    );
    var cancelled = false;
    unawaited(
      cancelWhen?.then((_) {
        cancelled = true;
        return call.cancel();
      }),
    );
    try {
      final r = await call;
      final stats = _parse(
        () => TensorStatsResult.parse(r.statsJson),
        'statistics report',
      );
      return stats;
    } on GrpcError catch (error) {
      if (cancelled && error.code == StatusCode.cancelled) {
        throw AppError(
          ErrorCode.taskCancelled,
          'The calculation was cancelled.',
          component: 'tensors',
        );
      }
      rethrow;
    }
  });

  static const _describeTimeout = Duration(minutes: 2);
  static const _inferenceTimeout = Duration(minutes: 10);
  static const _cameraListTimeout = Duration(seconds: 30);

  /// The model's signature, for the playground. Runs nothing.
  Future<ModelSignature> describeModel(String path) => _guard(() async {
    final r = await _inference.describeModel(
      pb.DescribeModelRequest(requestId: _requestId(), path: path),
      options: CallOptions(timeout: _describeTimeout),
    );
    return _parse(() => ModelSignature.parse(r.signatureJson), 'signature');
  });

  /// One inference. [mode] is `image`, `text` or `tensors`; [image] holds the
  /// encoded picture for image mode. When [cancelWhen] completes first, the
  /// call is cancelled on the wire and this throws an [AppError] with
  /// [ErrorCode.taskCancelled].
  Future<InferenceResult> runInference(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  }) => _guard(() async {
    final call = _inference.runInference(
      pb.RunInferenceRequest(
        requestId: _requestId(),
        path: path,
        mode: mode,
        optionsJson: jsonEncode(options),
        image: image,
        provider: provider,
      ),
      options: CallOptions(timeout: _inferenceTimeout),
    );
    var cancelled = false;
    unawaited(
      cancelWhen?.then((_) {
        cancelled = true;
        return call.cancel();
      }),
    );
    final InferenceResult result;
    try {
      final r = await call;
      result = _parse(() => InferenceResult.parse(r.resultJson), 'result');
    } on GrpcError catch (error) {
      if (cancelled && error.code == StatusCode.cancelled) {
        throw AppError(
          ErrorCode.taskCancelled,
          'The run was cancelled.',
          component: 'playground',
        );
      }
      rethrow;
    }
    return result;
  });

  /// The cameras the worker can open, or the reason it cannot.
  Future<CameraList> listCameras() => _guard(() async {
    final r = await _camera.listCameras(
      pb.ListCamerasRequest(requestId: _requestId()),
      options: CallOptions(timeout: _cameraListTimeout),
    );
    return CameraList(
      cameras: [
        for (final c in r.cameras) CameraDevice(index: c.index, name: c.name),
      ],
      problem: r.problem,
    );
  });

  /// Live frames and predictions. The stream ends when the subscription is
  /// cancelled, and that cancels the call, which releases the camera.
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  }) async* {
    final frames = _inference.streamCamera(
      pb.StreamCameraRequest(
        requestId: _requestId(),
        path: path,
        cameraIndex: cameraIndex,
        optionsJson: jsonEncode(options),
        provider: provider,
        maxFps: maxFps,
      ),
    );
    try {
      await for (final frame in frames) {
        yield CameraFrameResult.fromParts(
          jpeg: frame.jpeg,
          resultJson: frame.resultJson,
          timestampMs: frame.timestampUnixMs.toInt(),
          error: frame.error,
        );
      }
    } on GrpcError catch (error) {
      throw _translate(error, null);
    } finally {
      // Runs when the listener cancels: this is what stops the worker.
      unawaited(frames.cancel());
    }
  }

  /// A model's answer, piece by piece. The stream ends with the stats; when
  /// the listener cancels, that cancels the call, which stops the model.
  Stream<GenerationEvent> generate(
    String path,
    Map<String, Object?> request,
  ) async* {
    final events = _inference.generate(
      pb.GenerateRequest(
        requestId: _requestId(),
        path: path,
        requestJson: jsonEncode(request),
      ),
    );
    try {
      await for (final event in events) {
        yield GenerationEvent.parse(event.eventJson);
      }
    } on GrpcError catch (error) {
      throw _translate(error, null);
    } finally {
      unawaited(events.cancel());
    }
  }

  KernelState _kernelState(pb.KernelInfo info) => KernelState(
    state: info.state,
    python: info.python,
    pythonVersion: info.pythonVersion,
    problem: info.problem,
    sandbox: info.sandbox,
  );

  /// Starts the notebook's kernel, with the given Python, unless it runs.
  Future<KernelState> startKernel(
    String notebook, {
    required String python,
    String workingDir = '',
    Map<String, String> environment = const {},
    Map<String, Object?> sandbox = const {},
  }) => _guard(
    () async => _kernelState(
      await _notebooks.startKernel(
        pb.StartKernelRequest(
          requestId: _requestId(),
          path: notebook,
          python: python,
          workingDir: workingDir,
          envJson: jsonEncode(environment),
          sandboxJson: sandbox.isEmpty ? '' : jsonEncode(sandbox),
        ),
        options: CallOptions(
          timeout: const Duration(minutes: 2),
          metadata: _placeOfNotebook(notebook),
        ),
      ),
    ),
  );

  /// Runs code and reports what it prints and shows, ending with `done`.
  /// Cancelling the listener interrupts the cell.
  Stream<CellEvent> execute(String notebook, String code) async* {
    final events = _notebooks.execute(
      pb.ExecuteRequest(requestId: _requestId(), path: notebook, code: code),
      options: CallOptions(metadata: _placeOfNotebook(notebook)),
    );
    try {
      await for (final event in events) {
        yield CellEvent.parse(event.eventJson);
      }
    } on GrpcError catch (error) {
      throw _translate(error, null);
    } finally {
      unawaited(events.cancel());
    }
  }

  Future<KernelState> interruptKernel(String notebook) => _guard(
    () async => _kernelState(
      await _notebooks.interrupt(
        pb.KernelRequest(requestId: _requestId(), path: notebook),
        options: CallOptions(
          timeout: _timeout,
          metadata: _placeOfNotebook(notebook),
        ),
      ),
    ),
  );

  /// A fresh kernel: every variable is forgotten.
  Future<KernelState> restartKernel(
    String notebook, {
    Map<String, Object?> sandbox = const {},
  }) => _guard(
    () async => _kernelState(
      await _notebooks.restart(
        pb.StartKernelRequest(
          requestId: _requestId(),
          path: notebook,
          // The project's policy as it is now, which may have changed.
          sandboxJson: sandbox.isEmpty ? '' : jsonEncode(sandbox),
        ),
        options: CallOptions(
          timeout: const Duration(minutes: 2),
          metadata: _placeOfNotebook(notebook),
        ),
      ),
    ),
  );

  Future<KernelState> stopKernel(String notebook) => _guard(
    () async => _kernelState(
      await _notebooks.stop(
        pb.KernelRequest(requestId: _requestId(), path: notebook),
        options: CallOptions(
          timeout: _timeout,
          metadata: _placeOfNotebook(notebook),
        ),
      ),
    ),
  );

  Future<KernelState> kernelState(String notebook) => _guard(
    () async => _kernelState(
      await _notebooks.getKernel(
        pb.KernelRequest(requestId: _requestId(), path: notebook),
        options: CallOptions(
          timeout: _timeout,
          metadata: _placeOfNotebook(notebook),
        ),
      ),
    ),
  );

  static T _parse<T>(T Function() parse, String what) {
    try {
      return parse();
    } on FormatException catch (error) {
      throw AppError(
        ErrorCode.internalError,
        'The worker sent a $what this version of ML Studio cannot read.',
        component: 'ipc',
        details: error.message,
      );
    }
  }

  Future<DatasetDescription> describeDataset(
    String path, {
    String options = '',
    bool refresh = false,
  }) => _guard(() async {
    final r = await _datasets.describeDataset(
      pb.DescribeDatasetRequest(
        requestId: _requestId(),
        path: path,
        optionsJson: options,
        refresh: refresh,
      ),
      options: CallOptions(timeout: _parseTimeout),
    );
    return DatasetDescription.fromJson(
      jsonDecode(r.descriptionJson) as Map<String, dynamic>,
    );
  });

  Future<SamplePage> listSamples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 60,
  }) => _guard(() async {
    final r = await _datasets.listSamples(
      pb.ListSamplesRequest(
        requestId: _requestId(),
        path: path,
        optionsJson: options,
        split: split,
        classIndex: classIndex,
        problemsOnly: problemsOnly,
        offset: offset,
        limit: limit,
      ),
      options: CallOptions(timeout: _parseTimeout),
    );
    return SamplePage.fromJson(jsonDecode(r.pageJson) as Map<String, dynamic>);
  });

  Future<SampleDetail> readSample(
    String path,
    int sampleId, {
    String options = '',
    int maxSide = 320,
  }) => _guard(() async {
    final r = await _datasets.readSample(
      pb.ReadSampleRequest(
        requestId: _requestId(),
        path: path,
        optionsJson: options,
        sampleId: sampleId,
        maxSide: maxSide,
      ),
      options: CallOptions(timeout: _parseTimeout),
    );
    return SampleDetail.fromJson(
      jsonDecode(r.sampleJson) as Map<String, dynamic>,
      Uint8List.fromList(r.image),
    );
  });

  Future<void> startTask(
    String taskId,
    String taskType,
    Map<String, Object?> configuration,
  ) => _guard(() async {
    _taskPlaces[taskId] = _placeOfTask(taskType, configuration);
    await _tasks.startTask(
      pb.StartTaskRequest(
        requestId: _requestId(),
        taskId: taskId,
        taskType: taskType,
        configurationJson: utf8.encode(jsonEncode(configuration)),
      ),
      options: CallOptions(timeout: _timeout, metadata: _taskPlaces[taskId]),
    );
  }, taskId: taskId);

  /// Making or changing a project's environment runs in the app-wide process;
  /// every other task runs on the project's own Python.
  static Map<String, String> _placeOfTask(
    String taskType,
    Map<String, Object?> configuration,
  ) {
    final project = configuration['project'];
    if (taskType.startsWith('project_env.')) {
      return {scopeHeader: 'app', projectHeader: ?(project as String?)};
    }
    return {projectHeader: ?(project as String?)};
  }

  /// False when the worker does not know the task.
  Future<bool> cancelTask(String taskId) => _guard(() async {
    final response = await _tasks.cancelTask(
      pb.CancelTaskRequest(requestId: _requestId(), taskId: taskId),
      options: CallOptions(timeout: _timeout, metadata: _taskPlaces[taskId]),
    );
    return response.accepted;
  }, taskId: taskId);

  /// Replays the task's events, then follows it until it finishes.
  Stream<TaskUpdate> taskEvents(String taskId) async* {
    try {
      final events = _tasks.streamTaskEvents(
        pb.StreamTaskEventsRequest(taskId: taskId),
        options: CallOptions(metadata: _taskPlaces[taskId]),
      );
      await for (final event in events) {
        final payload =
            jsonDecode(utf8.decode(event.payloadJson)) as Map<String, dynamic>;
        yield TaskUpdate(
          status: event.eventType == 'status'
              ? TaskStatus.values.byName(payload['status'] as String)
              : null,
          progress: (payload['progress'] as num?)?.toDouble(),
          error: payload['error'] as String?,
          output: payload['output'] as String?,
          metrics: event.eventType == 'metrics' ? payload : null,
          log: event.eventType == 'log' ? payload['text'] as String? : null,
          details: event.eventType == 'status' ? payload : null,
        );
      }
    } on GrpcError catch (error) {
      throw _translate(error, taskId);
    }
  }

  Future<void> close() => _channel.terminate();

  Future<T> _guard<T>(Future<T> Function() call, {String? taskId}) async {
    try {
      return await call();
    } on GrpcError catch (error) {
      throw _translate(error, taskId);
    }
  }

  static AppError _translate(GrpcError error, String? taskId) {
    // Adapter failures carry a stable code and a message written for users.
    final adapterCode = error.trailers?['x-mlstudio-error-code'];
    if (adapterCode == 'PROJECT_ENV_MISSING' ||
        adapterCode == 'PROJECT_REQUIRED') {
      // The binder says which project has no Python yet, and what to do.
      return AppError(
        ErrorCode.dependencyMissing,
        error.message ??
            'This project has no Python environment yet. Create it in Python '
                'packages first.',
        component: 'binder',
        recoverable: true,
      );
    }
    if (adapterCode != null) {
      return AppError(
        ErrorCode.values.firstWhere(
          (c) => c.wireName == adapterCode,
          orElse: () => ErrorCode.internalError,
        ),
        error.message ?? 'The worker could not read the model.',
        component: 'adapter',
        recoverable: true,
      );
    }
    // An older worker does not have every method the app knows.
    if (error.code == StatusCode.unimplemented) {
      return AppError(
        ErrorCode.dependencyMissing,
        'The running Python worker does not support this yet. Update the '
        'worker and restart it.',
        component: 'ipc',
        details: error.message,
        recoverable: true,
      );
    }
    // grpc-dart reports a dropped connection as UNKNOWN, so the transport
    // message is what tells it apart from a server-side exception.
    final connectionLost =
        error.code == StatusCode.unknown &&
        (error.message ?? '').startsWith('HTTP/2 error');
    final code = switch (error.code) {
      _ when connectionLost => ErrorCode.workerDisconnected,
      StatusCode.invalidArgument ||
      StatusCode.alreadyExists ||
      StatusCode.notFound => ErrorCode.invalidRequest,
      StatusCode.resourceExhausted => ErrorCode.resourceExhausted,
      StatusCode.unavailable ||
      StatusCode.deadlineExceeded ||
      StatusCode.cancelled => ErrorCode.workerDisconnected,
      _ => ErrorCode.internalError,
    };
    return AppError(
      code,
      code == ErrorCode.workerDisconnected
          ? 'The Python worker is not responding.'
          : 'The Python worker rejected the request.',
      component: 'ipc',
      details: '${error.codeName}: ${error.message ?? ''}',
      taskId: taskId,
      recoverable: code != ErrorCode.internalError,
    );
  }
}
