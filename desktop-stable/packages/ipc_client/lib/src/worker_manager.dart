import 'dart:async';

import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'host_client.dart';
import 'host_support.dart';
import 'runtime_client.dart';

enum WorkerState { stopped, starting, ready, stopping, failed }

/// The Python runtime as the app sees it: whether it can be used, what it
/// offers, and a way to stop its services and start them again. The runtime
/// itself is the host's (`crates/studio-host`): its services start when a call
/// needs them and run in the project's sandbox, so there is no process here to
/// supervise and [processId] is always null.
class WorkerManager {
  WorkerManager(this.host, {this.projects, this.onLog});

  /// Null when the host's library was not found.
  final HostClient? host;

  /// Which folder the host's project of each call is. Made from [host].
  final HostProjects? projects;
  final void Function(String line)? onLog;

  WorkerState _state = WorkerState.stopped;
  WorkerInfo? _info;
  AppError? _error;
  RuntimeClient? _client;
  Future<void>? _starting;
  final _changes = StreamController<WorkerState>.broadcast();

  WorkerState get state => _state;
  WorkerInfo? get info => _info;
  AppError? get error => _error;
  int? get processId => null;
  Stream<WorkerState> get changes => _changes.stream;

  /// The project in front: what its services do is what the screens show.
  String? get project => projects?.current;
  set project(String? root) {
    projects?.current = root;
    onProject?.call(root);
  }

  /// Told when the project in front changes.
  void Function(String? root)? onProject;

  RuntimeClient? get client => _state == WorkerState.ready ? _client : null;

  /// The client, starting the runtime first when it is not up (idle, or failed earlier: that is tried again), so a screen
  /// never has to tell the person to start it. Throws the reason when it cannot be started.
  Future<RuntimeClient> ensureClient() async {
    if (_state != WorkerState.ready) await start();
    final ready = client;
    if (ready != null) return ready;
    throw _error ??
        AppError(
          ErrorCode.workerDisconnected,
          'The Python runtime could not be started.',
          component: 'worker',
          recoverable: true,
        );
  }

  /// Failures are reported through [state] and [error], not thrown.
  Future<void> start() {
    if (_state == WorkerState.ready) return Future.value();
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  Future<void> stop() async {
    await _starting;
    final client = _client;
    if (client == null) {
      _error = null;
      _set(WorkerState.stopped);
      return;
    }
    _set(WorkerState.stopping);
    try {
      await client.restartServices();
    } on AppError catch (error) {
      onLog?.call('stopping the services failed: ${error.message}');
    }
    _client = null;
    _set(WorkerState.stopped);
  }

  Future<void> dispose() async {
    await stop();
    await _changes.close();
  }

  Future<void> _start() async {
    _error = null;
    _info = null;
    final host = this.host;
    final projects = this.projects;
    if (host == null || projects == null) {
      _fail(
        AppError(
          ErrorCode.dependencyMissing,
          'The ML Studio host library was not found.',
          component: 'worker',
          details:
              'Build it with "cargo build" in crates/studio-bridge, or set '
              'ML_STUDIO_BRIDGE to libmlstudio_bridge.',
          recoverable: true,
        ),
      );
      return;
    }
    _set(WorkerState.starting);
    final client = RuntimeClient(host, projects);
    try {
      _info = await client.describe();
      _client = client;
      _set(WorkerState.ready);
    } on AppError catch (error) {
      _fail(error);
    }
  }

  void _fail(AppError error) {
    _error = error;
    _client = null;
    onLog?.call('${error.message} ${error.details ?? ''}');
    _set(WorkerState.failed);
  }

  void _set(WorkerState next) {
    if (_state == next) return;
    _state = next;
    if (!_changes.isClosed) _changes.add(next);
  }
}
