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
    'a runtime crash fails that call, then the binder restarts it',
    () async {
      final manager = WorkerManager(systemRuntime());
      addTearDown(manager.dispose);
      await manager.start();
      expect(manager.state, WorkerState.ready, reason: manager.error?.details);
      final binder = manager.processId!;
      final runtime = (await children(binder)).single;

      Process.killPid(runtime, ProcessSignal.sigkill);
      await Future<void>.delayed(const Duration(milliseconds: 500));

      // The binder is still there and serves the next call with a new process.
      await manager.client!.inspectArtifact(
        File(fixture('onnx/tiny_cnn.onnx')).resolveSymbolicLinksSync(),
      );
      expect(manager.state, WorkerState.ready);
      expect(manager.processId, binder);
      expect((await children(binder)).single, isNot(runtime));
    },
    skip: Platform.isWindows ? 'needs pgrep' : null,
  );

  test('stopping or killing the binder leaves no runtime behind', () async {
    for (final kill in [false, true]) {
      final manager = WorkerManager(systemRuntime());
      await manager.start();
      final runtime = (await children(manager.processId!)).single;
      if (kill) {
        Process.killPid(manager.processId!, ProcessSignal.sigkill);
      }
      await manager.dispose();
      for (var i = 0; i < 100 && await alive(runtime); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await alive(runtime), isFalse, reason: 'kill: $kill');
    }
  }, skip: Platform.isWindows ? 'needs pgrep' : null);

  test('a running call can still be cancelled through the binder', () async {
    final manager = WorkerManager(systemRuntime());
    addTearDown(manager.dispose);
    await manager.start();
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
