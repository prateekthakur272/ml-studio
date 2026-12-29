import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:grpc/grpc.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import 'runtime_client.dart';
import 'worker_config.dart';

enum WorkerState { stopped, starting, ready, stopping, failed }

/// Spawns, supervises and stops one Python worker process.
class WorkerManager {
  WorkerManager(
    this.config, {
    this.onLog,
    this.startTimeout = const Duration(seconds: 30),
    this.stopTimeout = const Duration(seconds: 5),
  });

  /// Null when no usable Python environment was found.
  final WorkerConfig? config;
  final void Function(String line)? onLog;
  final Duration startTimeout;

  /// After this, a worker that ignored the shutdown request is killed.
  final Duration stopTimeout;

  WorkerState _state = WorkerState.stopped;
  WorkerInfo? _info;
  AppError? _error;
  Process? _process;
  RuntimeClient? _client;
  Directory? _socketDirectory;
  Future<void>? _starting;
  final _changes = StreamController<WorkerState>.broadcast();
  final _stderrTail = <String>[];

  WorkerState get state => _state;
  WorkerInfo? get info => _info;
  AppError? get error => _error;
  int? get processId => _process?.pid;
  Stream<WorkerState> get changes => _changes.stream;

  /// Non-null only while [state] is ready.
  String? _project;

  /// The project in front: its Python runs the services the user is using.
  String? get project => _project;
  set project(String? root) {
    _project = root;
    _client?.project = root;
  }

  RuntimeClient? get client => _state == WorkerState.ready ? _client : null;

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
    final process = _process;
    if (process == null) {
      _error = null;
      _set(WorkerState.stopped);
      return;
    }
    _set(WorkerState.stopping);
    await _client?.close();
    _client = null;
    // Closing stdin asks the worker to shut down.
    try {
      await process.stdin.close();
    } on IOException catch (error) {
      onLog?.call('stdin already closed: $error');
    }
    await process.exitCode.timeout(
      stopTimeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return process.exitCode;
      },
    );
  }

  Future<void> dispose() async {
    await stop();
    await _changes.close();
  }

  Future<void> _start() async {
    final config = this.config;
    _error = null;
    _info = null;
    _stderrTail.clear();
    if (config == null) {
      _fail(
        AppError(
          ErrorCode.dependencyMissing,
          'No Python worker environment was found.',
          component: 'worker',
          details:
              'Run "python scripts/dev.py setup" and "python binder/dev.py '
              'build", or set ML_STUDIO_BINDER.',
          recoverable: true,
        ),
      );
      return;
    }
    _set(WorkerState.starting);
    try {
      await _spawnAndConnect(config);
    } on Object catch (error) {
      final failure = error is AppError
          ? error
          : AppError(
              ErrorCode.workerDisconnected,
              'The Python worker could not be started.',
              component: 'worker',
              details: '$error\n${_stderrTail.join('\n')}',
              recoverable: true,
            );
      _process?.kill(ProcessSignal.sigkill);
      await _process?.exitCode;
      _fail(failure);
    }
  }

  Future<void> _spawnAndConnect(WorkerConfig config) async {
    final random = Random.secure();
    final token = base64Url.encode(
      List.generate(32, (_) => random.nextInt(256)),
    );
    String? socketPath;
    if (!Platform.isWindows) {
      // createTemp yields a directory private to this user.
      _socketDirectory = await Directory.systemTemp.createTemp('mls');
      socketPath = p.join(_socketDirectory!.path, 'w.sock');
    }

    const inherited = [
      'PATH',
      'HOME',
      'TMPDIR',
      'TEMP',
      'TMP',
      'SystemRoot',
      'USERPROFILE',
      'LANG',
      // Read by the binder and the runtime, not by the app.
      'ML_STUDIO_SERVICES',
      'ML_STUDIO_PYTHON',
    ];
    final process = await Process.start(
      config.binder,
      [
        if (socketPath != null) ...['--socket', socketPath] else '--tcp',
      ],
      environment: {
        for (final name in inherited) name: ?Platform.environment[name],
        'MLSTUDIO_TOKEN': token,
      },
      includeParentEnvironment: false,
    );
    _process = process;
    unawaited(process.exitCode.then((code) => _onExit(process, code)));

    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          onLog?.call(line);
          _stderrTail.add(line);
          if (_stderrTail.length > 20) _stderrTail.removeAt(0);
        });

    final ready = Completer<Map<String, dynamic>>();
    process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (ready.isCompleted) return;
            try {
              final message = jsonDecode(line);
              if (message is Map<String, dynamic> &&
                  message['event'] == 'ready') {
                ready.complete(message);
                return;
              }
            } on FormatException {
              // Not the handshake; fall through to the log.
            }
            onLog?.call(line);
          },
          onDone: () {
            if (!ready.isCompleted) {
              ready.completeError(StateError('worker exited during startup'));
            }
          },
        );
    final handshake = await ready.future.timeout(startTimeout);

    final channel = ClientChannel(
      socketPath == null
          ? InternetAddress.loopbackIPv4
          : InternetAddress(socketPath, type: InternetAddressType.unix),
      port: socketPath == null ? handshake['port'] as int : 0,
      options: const ChannelOptions(
        credentials: ChannelCredentials.insecure(authority: 'localhost'),
      ),
    );
    final client = RuntimeClient(channel, token)..project = _project;
    _client = client;
    _info = await client.describe();
    if (!identical(_process, process)) {
      throw StateError('worker exited during startup');
    }
    _set(WorkerState.ready);
  }

  void _onExit(Process process, int code) {
    if (!identical(_process, process)) return;
    _process = null;
    final client = _client;
    _client = null;
    unawaited(client?.close());
    final socketDirectory = _socketDirectory;
    _socketDirectory = null;
    try {
      socketDirectory?.deleteSync(recursive: true);
    } on FileSystemException catch (error) {
      onLog?.call('could not remove socket directory: $error');
    }
    switch (_state) {
      case WorkerState.stopping:
        _set(WorkerState.stopped);
      case WorkerState.ready:
        _fail(
          AppError(
            ErrorCode.workerDisconnected,
            'The Python worker stopped unexpectedly.',
            component: 'worker',
            details: 'exit code $code\n${_stderrTail.join('\n')}',
            recoverable: true,
          ),
        );
      // Startup failures are reported by _start.
      case WorkerState.starting || WorkerState.stopped || WorkerState.failed:
        break;
    }
  }

  void _fail(AppError error) {
    _error = error;
    onLog?.call(
      '${error.diagnosticId} ${error.code.wireName} ${error.details}',
    );
    _set(WorkerState.failed);
  }

  void _set(WorkerState state) {
    if (_state == state) return;
    _state = state;
    if (!_changes.isClosed) _changes.add(state);
  }
}
