@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'system.dart';

/// The app's client against the built runtime. `scripts/dev.py setup` first.
void main() {
  final config = systemRuntime();
  late WorkerManager manager;

  setUp(() => manager = WorkerManager(config));
  tearDown(() => manager.dispose());

  test('starts, reports health and capabilities, stops', () async {
    await manager.start();
    manager.project = await systemProject();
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
    manager.project = await systemProject();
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
    manager.project = await systemProject();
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
    manager.project = await systemProject();
    await expectLater(
      manager.client!.startTask('a', 'training', {}),
      throwsA(
        isA<AppError>().having((e) => e.code, 'code', ErrorCode.invalidRequest),
      ),
    );
  });

  test('reports a crash, fails the stream, and can restart', () async {
    await manager.start();
    manager.project = await systemProject();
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
    manager.project = await systemProject();
    final path = fixture('onnx/tiny_cnn.onnx');
    final inspection = await manager.client!.inspectArtifact(path);
    expect(inspection.artifactKind, 'complete');
    expect(inspection.nodeCount, 5);
    final bytes = await manager.client!.getGraph(path);
    expect(String.fromCharCodes(bytes), contains('"schema_version":"1.1"'));
  });

  test('maps adapter failures to their error codes', () async {
    await manager.start();
    manager.project = await systemProject();
    final path = fixture('onnx/corrupt.onnx');
    final corrupt = throwsA(
      isA<AppError>().having((e) => e.code, 'code', ErrorCode.artifactCorrupt),
    );
    await expectLater(manager.client!.inspectArtifact(path), corrupt);
    await expectLater(manager.client!.getGraph(path), corrupt);
  });
}
