@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:test/test.dart';

/// These run against the real Python worker. `scripts/dev.py setup` first.
void main() {
  final config = WorkerConfig.discover(searchFrom: [Directory.current.path]);
  late WorkerManager manager;

  setUp(() => manager = WorkerManager(config));
  tearDown(() => manager.dispose());

  test('starts, reports health and capabilities, stops', () async {
    await manager.start();
    expect(
      manager.state,
      WorkerState.ready,
      reason: '${manager.error?.details}',
    );
    expect(
      manager.info!.supportedOperations,
      contains('diagnostics.self_test'),
    );
    expect(
      manager.info!.supportedFormats,
      containsAll([
        'onnx',
        'safetensors',
        'pytorch',
        'tflite',
        'gguf',
        'numpy',
      ]),
    );
    await manager.stop();
    expect(manager.state, WorkerState.stopped);
    expect(manager.processId, isNull);
  });

  test('streams a task to completion', () async {
    await manager.start();
    final client = manager.client!;
    await client.startTask('a', 'diagnostics.self_test', {
      'steps': 3,
      'step_seconds': 0,
    });
    final updates = await client.taskEvents('a').toList();
    expect(updates.map((u) => u.status).nonNulls, [
      TaskStatus.running,
      TaskStatus.completed,
    ]);
    expect(updates.map((u) => u.progress).nonNulls.last, 1);
  });

  test('cancels a running task', () async {
    await manager.start();
    final client = manager.client!;
    await client.startTask('a', 'diagnostics.self_test', {
      'steps': 100,
      'step_seconds': 1,
    });
    final updates = client.taskEvents('a').toList();
    expect(await client.cancelTask('a'), isTrue);
    expect((await updates).last.status, TaskStatus.cancelled);
    expect(await client.cancelTask('unknown'), isFalse);
  });

  test('maps rejected requests to structured errors', () async {
    await manager.start();
    await expectLater(
      manager.client!.startTask('a', 'training', {}),
      throwsA(
        isA<AppError>().having((e) => e.code, 'code', ErrorCode.invalidRequest),
      ),
    );
  });

  test('reports a crash, fails the stream, and can restart', () async {
    await manager.start();
    final client = manager.client!;
    await client.startTask('a', 'diagnostics.self_test', {
      'steps': 100,
      'step_seconds': 1,
    });
    final stream = expectLater(
      client.taskEvents('a'),
      emitsThrough(
        emitsError(
          isA<AppError>().having(
            (e) => e.code,
            'code',
            ErrorCode.workerDisconnected,
          ),
        ),
      ),
    );
    final failed = manager.changes.firstWhere((s) => s == WorkerState.failed);
    Process.killPid(manager.processId!, ProcessSignal.sigkill);
    await failed;
    await stream;
    expect(manager.error!.code, ErrorCode.workerDisconnected);
    expect(manager.client, isNull);

    await manager.restart();
    expect(manager.state, WorkerState.ready);
  });

  test('inspects a model and streams its graph', () async {
    await manager.start();
    final fixtures = '${config!.runtimeDirectory}/../fixtures/onnx';
    final path = File('$fixtures/tiny_cnn.onnx').absolute.path;
    final inspection = await manager.client!.inspectArtifact(path);
    expect(inspection.artifactKind, 'complete');
    expect(inspection.nodeCount, 5);
    final bytes = await manager.client!.getGraph(path);
    expect(String.fromCharCodes(bytes), contains('"schema_version":"1.1"'));
  });

  test('maps adapter failures to their error codes', () async {
    await manager.start();
    final fixtures = '${config!.runtimeDirectory}/../fixtures/onnx';
    final path = File('$fixtures/corrupt.onnx').absolute.path;
    final corrupt = throwsA(
      isA<AppError>().having((e) => e.code, 'code', ErrorCode.artifactCorrupt),
    );
    await expectLater(manager.client!.inspectArtifact(path), corrupt);
    await expectLater(manager.client!.getGraph(path), corrupt);
  });

  test('explains a missing environment', () async {
    final unconfigured = WorkerManager(null);
    await unconfigured.start();
    expect(unconfigured.state, WorkerState.failed);
    expect(unconfigured.error!.code, ErrorCode.dependencyMissing);
    await unconfigured.dispose();
  });

  test('times out and kills a worker that never becomes ready', () async {
    final directory = Directory.systemTemp.createTempSync('mlsfake');
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/run_worker.py')
        .writeAsStringSync('import time\ntime.sleep(60)\n');
    final hung = WorkerManager(
      WorkerConfig(
        pythonExecutable: config!.pythonExecutable,
        runtimeDirectory: directory.path,
      ),
      startTimeout: const Duration(seconds: 1),
    );
    await hung.start();
    expect(hung.state, WorkerState.failed);
    expect(hung.processId, isNull);
    await hung.dispose();
  });
}
