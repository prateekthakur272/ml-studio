@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'system.dart';

/// The runtime's own Python, which has ipykernel for its tests.
String get _python => p.join(
  p.dirname(p.dirname(p.dirname(systemRuntime().binder))),
  'runtime',
  '.venv',
  Platform.isWindows ? 'Scripts' : 'bin',
  Platform.isWindows ? 'python.exe' : 'python',
);

Future<String> _printed(
  RuntimeClient client,
  String notebook,
  String code,
) async {
  final events = await client.execute(notebook, code).toList();
  expect(events.last.type, 'done');
  return [
    for (final e in events)
      if (e.type == 'stream') e.text,
    for (final e in events)
      if (e.type == 'result') '${e.data['text/plain']}',
    for (final e in events)
      if (e.type == 'error') 'ERROR ${e.errorName}',
  ].join();
}

void main() {
  test('each notebook has its own kernel, through the binder', () async {
    final root = Directory.systemTemp.createTempSync('mls-nb-');
    addTearDown(() => root.deleteSync(recursive: true));
    final a = p.join(root.path, 'a.ipynb');
    final b = p.join(root.path, 'b.ipynb');
    final worker = WorkerManager(systemRuntime());
    addTearDown(worker.dispose);
    await worker.start();
    worker.project = await systemProject();
    final client = worker.client!;

    final state = await client.startKernel(a, python: _python);
    expect(state.state, 'idle');
    expect(state.pythonVersion, isNotEmpty);
    await client.startKernel(
      b,
      python: _python,
      environment: {'MLSTUDIO_PROJECT': root.path},
    );

    expect(await _printed(client, a, 'x = 41\nx + 1'), '42');
    // A variable of one notebook does not exist in the other.
    expect(await _printed(client, b, 'x'), 'ERROR NameError');
    expect(await _printed(client, a, 'x'), '41');
    expect(
      await _printed(
        client,
        b,
        "import os\nprint(os.environ['MLSTUDIO_PROJECT'])",
      ),
      '${root.path}\n',
    );

    await client.restartKernel(a);
    expect(await _printed(client, a, 'x'), 'ERROR NameError');
    expect((await client.kernelState(b)).running, isTrue);

    expect((await client.stopKernel(a)).state, 'none');
    expect((await client.kernelState(b)).running, isTrue);
  });

  test(
    'a long cell can be interrupted and the kernel is still there',
    () async {
      final root = Directory.systemTemp.createTempSync('mls-nb-');
      addTearDown(() => root.deleteSync(recursive: true));
      final nb = p.join(root.path, 'slow.ipynb');
      final worker = WorkerManager(systemRuntime());
      addTearDown(worker.dispose);
      await worker.start();
      worker.project = await systemProject();
      final client = worker.client!;
      await client.startKernel(nb, python: _python);

      final events = <CellEvent>[];
      final done = client
          .execute(nb, 'import time\nvalue = 7\ntime.sleep(60)')
          .forEach(events.add);
      while (!events.any((e) => e.type == 'input')) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await client.interruptKernel(nb);
      await done;
      expect(events.last.status, 'aborted');
      expect(await _printed(client, nb, 'value'), '7');
    },
  );

  test('a Python without ipykernel is refused with a reason', () async {
    final root = Directory.systemTemp.createTempSync('mls-nb-');
    addTearDown(() => root.deleteSync(recursive: true));
    final worker = WorkerManager(systemRuntime());
    addTearDown(worker.dispose);
    await worker.start();
    worker.project = await systemProject();
    await expectLater(
      worker.client!.startKernel(
        p.join(root.path, 'n.ipynb'),
        python: p.join(root.path, 'nothing'),
      ),
      throwsA(
        isA<Object>().having((e) => '$e', 'text', contains('Choose a Python')),
      ),
    );
  });
}
