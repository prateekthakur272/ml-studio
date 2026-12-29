import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
  test('a dataset is described, listed and read through the binder', () async {
    final root = Directory.systemTemp.createTempSync('mls-dataset-');
    addTearDown(() => root.deleteSync(recursive: true));
    for (final name in ['cat', 'dog']) {
      final folder = Directory(p.join(root.path, name))..createSync();
      File(p.join(folder.path, 'a.png')).writeAsBytesSync(_png);
    }
    final worker = WorkerManager(systemRuntime());
    addTearDown(worker.dispose);
    await worker.start();
    worker.project = await systemProject();
    final client = worker.client!;

    final found = await client.describeDataset(root.path);
    expect((found.format, found.sampleCount), ('folders', 2));
    final page = await client.listSamples(root.path, classIndex: 1);
    expect(page.samples.single.label, 'dog');
    final sample = await client.readSample(root.path, page.samples.single.id);
    expect(sample.image, isNotEmpty);
  });
}
