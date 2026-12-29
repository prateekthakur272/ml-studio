@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'system.dart';

/// What the binder adds between the app and the runtime.
void main() {
  /// Process ids of the children of [parent].
  Future<List<int>> children(int parent) async {
    final result = await Process.run('pgrep', ['-P', '$parent']);
    return [
      for (final line in '${result.stdout}'.split('\n'))
        if (line.trim().isNotEmpty) int.parse(line.trim()),
    ];
  }

  Future<bool> alive(int pid) async =>
      (await Process.run('ps', ['-p', '$pid'])).exitCode == 0;

  test(
    'each service and each model has its own process; one crash stays alone',
    () async {
      final manager = WorkerManager(systemRuntime());
      addTearDown(manager.dispose);
      await manager.start();
      manager.project = await systemProject();
      expect(manager.state, WorkerState.ready, reason: manager.error?.details);
      final binder = manager.processId!;
      final client = manager.client!;
      final onnx = File(fixture('onnx/tiny_cnn.onnx'))
          .resolveSymbolicLinksSync();
      final other = File(fixture('playground/image_nchw/classifier.onnx'))
          .resolveSymbolicLinksSync();

      // Services start on their first call, each in a process of its own.
      var known = await children(binder);
      expect(known, hasLength(1), reason: 'only the manager so far');
      await client.inspectArtifact(onnx);
      final inspector = (await children(binder)).toSet().difference({...known});
      expect(inspector, hasLength(1));
      known = await children(binder);

      await client.describeModel(onnx);
      final first = (await children(binder)).toSet().difference({...known});
      expect(first, hasLength(1), reason: 'a process for the first model');
      known = await children(binder);
      await client.describeModel(other);
      final second = (await children(binder)).toSet().difference({...known});
      expect(second, hasLength(1), reason: 'and one for the second');

      // Killing the first model's process fails only the next call for it.
      Process.killPid(first.single, ProcessSignal.sigkill);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await client.describeModel(other);
      await client.inspectArtifact(onnx);
      expect(await alive(second.single), isTrue);
      expect(await alive(inspector.single), isTrue);
      expect(manager.state, WorkerState.ready);
      expect(manager.processId, binder);

      // The crashed model starts again on its next call.
      await client.describeModel(onnx);
      final now = (await children(binder)).toSet();
      expect(now.contains(first.single), isFalse);
      expect(now, hasLength(4));
    },
    skip: Platform.isWindows ? 'needs pgrep' : null,
  );

  test('stopping or killing the binder leaves no runtime behind', () async {
    for (final kill in [false, true]) {
      final manager = WorkerManager(systemRuntime());
      await manager.start();
      manager.project = await systemProject();
      final onnx = File(fixture('onnx/tiny_cnn.onnx'))
          .resolveSymbolicLinksSync();
      await manager.client!.inspectArtifact(onnx);
      await manager.client!.describeModel(onnx);
      final runtimes = await children(manager.processId!);
      expect(runtimes.length, greaterThan(2));
      if (kill) {
        Process.killPid(manager.processId!, ProcessSignal.sigkill);
      }
      await manager.dispose();
      for (final runtime in runtimes) {
        for (var i = 0; i < 100 && await alive(runtime); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(await alive(runtime), isFalse, reason: 'kill: $kill');
      }
    }
  }, skip: Platform.isWindows ? 'needs pgrep' : null);

  test('a running call can still be cancelled through the binder', () async {
    final manager = WorkerManager(systemRuntime());
    addTearDown(manager.dispose);
    await manager.start();
    manager.project = await systemProject();
    final client = manager.client!;
    await client.startTask('c', 'diagnostics.self_test', {
      'steps': 100,
      'step_seconds': 1,
    });
    final updates = client.taskEvents('c').toList();
    expect(await client.cancelTask('c'), isTrue);
    expect((await updates).last.status, TaskStatus.cancelled);
  });
}
