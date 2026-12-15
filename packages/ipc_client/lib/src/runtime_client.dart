import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:grpc/grpc.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'generated/mlstudio/runtime/v1/runtime.pbgrpc.dart' as pb;

const protocolVersion = 1;
const _tokenHeader = 'x-mlstudio-token';

class WorkerInfo {
  const WorkerInfo({
    required this.workerVersion,
    required this.pythonVersion,
    required this.pythonExecutable,
    required this.supportedFormats,
    required this.supportedOperations,
    required this.frameworks,
  });

  final String workerVersion;
  final String pythonVersion;
  final String pythonExecutable;
  final List<String> supportedFormats;
  final List<String> supportedOperations;
  final List<String> frameworks;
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
  const TaskUpdate({this.status, this.progress, this.error});

  final TaskStatus? status;
  final double? progress;
  final String? error;
}

/// Typed client for one worker. Generated types do not leave this package.
class RuntimeClient {
  RuntimeClient(this._channel, String token)
    : _stub = pb.RuntimeServiceClient(
        _channel,
        options: CallOptions(metadata: {_tokenHeader: token}),
      );

  final ClientChannel _channel;
  final pb.RuntimeServiceClient _stub;
  static const _timeout = Duration(seconds: 10);
  static final _random = Random.secure();

  static CallOptions get _deadline => CallOptions(timeout: _timeout);
  static String _requestId() => _random.nextInt(1 << 32).toRadixString(16);

  Future<WorkerInfo> describe() => _guard(() async {
    final health = await _stub.getHealth(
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
    final capabilities = await _stub.getCapabilities(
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
    );
  });

  static const _parseTimeout = Duration(minutes: 5);

  Future<ArtifactInspection> inspectArtifact(String path) => _guard(() async {
    final r = await _stub.inspectArtifact(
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
    await for (final chunk in _stub.getGraph(
      pb.GetGraphRequest(requestId: _requestId(), path: path),
      options: CallOptions(timeout: _parseTimeout),
    )) {
      bytes.add(chunk.data);
    }
    return bytes.takeBytes();
  });

  Future<void> startTask(
    String taskId,
    String taskType,
    Map<String, Object?> configuration,
  ) => _guard(() async {
    await _stub.startTask(
      pb.StartTaskRequest(
        requestId: _requestId(),
        taskId: taskId,
        taskType: taskType,
        configurationJson: utf8.encode(jsonEncode(configuration)),
      ),
      options: _deadline,
    );
  }, taskId: taskId);

  /// False when the worker does not know the task.
  Future<bool> cancelTask(String taskId) => _guard(() async {
    final response = await _stub.cancelTask(
      pb.CancelTaskRequest(requestId: _requestId(), taskId: taskId),
      options: _deadline,
    );
    return response.accepted;
  }, taskId: taskId);

  /// Replays the task's events, then follows it until it finishes.
  Stream<TaskUpdate> taskEvents(String taskId) async* {
    try {
      final events = _stub.streamTaskEvents(
        pb.StreamTaskEventsRequest(taskId: taskId),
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
