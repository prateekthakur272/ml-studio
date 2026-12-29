@Timeout(Duration(minutes: 6))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'system.dart';

/// A 1x1 PNG.
const _png = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222, 0, 0, 0, 12, 73, 68, 65, //
  84, 8, 215, 99, 248, 207, 192, 0, 0, 3, 1, 1, 0, 24, 221, 141, 176, 0, //
  0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
];

void main() {
  test(
    'a classifier is trained through the binder and comes out as ONNX',
    () async {
      final root = Directory.systemTemp.createTempSync('mls-train-');
      addTearDown(() => root.deleteSync(recursive: true));
      final data = Directory(p.join(root.path, 'data'))..createSync();
      for (final name in ['cat', 'dog']) {
        final folder = Directory(p.join(data.path, name))..createSync();
        for (var i = 0; i < 10; i++) {
          File(p.join(folder.path, '$i.png')).writeAsBytesSync(_png);
        }
      }
      final worker = WorkerManager(systemRuntime());
      addTearDown(worker.dispose);
      await worker.start();
      worker.project = await systemProject();
      final client = worker.client!;

      await client.startTask('t', 'train.classifier', {
        'project': worker.project,
        'dataset': data.path,
        'dataset_options': jsonEncode({
          'split': {'train': 0.7, 'val': 0.3, 'test': 0.0, 'seed': 1},
        }),
        'run_dir': p.join(root.path, 'runs', 'one'),
        'output_dir': p.join(root.path, 'models'),
        'name': 'pets',
        'model': 'simple_cnn',
        'epochs': 2,
        'batch_size': 4,
        'image_size': 16,
        'device': 'cpu',
      });
      final updates = await client.taskEvents('t').toList();
      final end = updates.last;
      expect(end.status, TaskStatus.completed, reason: end.error);
      expect(updates.where((u) => u.metrics != null), hasLength(2));
      expect(end.details?['classes'], ['cat', 'dog']);
      expect(end.output, endsWith('pets.onnx'));
      expect(File(end.output!).existsSync(), isTrue);
      expect(
        File(p.join(root.path, 'runs', 'one', 'metrics.jsonl'))
            .readAsLinesSync(),
        hasLength(2),
      );

      // The product reads its own output.
      final found = await client.inspectArtifact(end.output!);
      expect(found.format, 'onnx');
      final signature = await client.describeModel(end.output!);
      expect(signature.classNames, ['cat', 'dog']);
    },
  );
}
