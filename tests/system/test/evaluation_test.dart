import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'system.dart';

void main() {
  test('an evaluation that cannot run fails with a reason', () async {
    final root = Directory.systemTemp.createTempSync('mls-eval-');
    addTearDown(() => root.deleteSync(recursive: true));
    final worker = WorkerManager(systemRuntime());
    addTearDown(worker.dispose);
    await worker.start();
    worker.project = await systemProject();
    final client = worker.client!;

    await client.startTask('e', 'evaluate.model', {
      'model': p.join(root.path, 'none.onnx'),
      'dataset': p.join(root.path, 'none'),
      'output': p.join(root.path, 'result.json'),
    });
    final updates = await client.taskEvents('e').toList();
    expect(updates.last.status, TaskStatus.failed);
    expect(updates.last.error, contains('not found'));
    expect(root.listSync(), isEmpty);
  });
}
