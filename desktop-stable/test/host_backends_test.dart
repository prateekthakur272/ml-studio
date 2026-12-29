import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_backend.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/packages/packages_backend.dart';
import 'package:path/path.dart' as p;

/// The app's notebook and package backends against the real Rust host (through
/// its C interface), the real runtime, `uv` and a real kernel in the sandbox.
/// Needs ML_STUDIO_BRIDGE, ML_STUDIO_PYTHON and ML_STUDIO_RUNTIME, `uv` on the
/// PATH and the network (or uv's cache): set ML_STUDIO_TEST_ENV=1 to run it.
void main() {
  final env = Platform.environment;
  final library = env['ML_STUDIO_BRIDGE'];
  final run = library != null && env['ML_STUDIO_TEST_ENV'] == '1';

  test(
    'a project gets its environment, then a notebook runs a cell in it',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'mlstudio.yaml'))
          .writeAsStringSync('version: 1\nname: t\n');
      final host = HostClient.start(library: library!, dataDir: data.path);
      addTearDown(host.close);
      final projects = HostProjects(host);
      final packages = HostPackagesBackend(host, projects);
      final notebooks = HostNotebookBackend(host, projects);
      final config = {'project': project.path};

      // Nothing yet.
      var updates = await packages.run('1', envList, config).toList();
      expect(updates.single.status, TaskStatus.completed);
      expect(updates.single.details!['ready'], isFalse);

      // Make it: progress lines come, then the finished environment.
      updates = await packages.run('2', envSync, {
        ...config,
        'packages': <String>[],
      }).toList();
      expect(
        updates.last.status,
        TaskStatus.completed,
        reason: '${updates.last.error}',
      );
      expect(updates.where((u) => u.log != null), isNotEmpty);
      expect(updates.last.details!['ready'], isTrue);
      final names = [
        for (final item in updates.last.details!['packages'] as List)
          (item as Map)['name'],
      ];
      expect(names, contains('ipykernel'));

      // A cell runs in the project's Python, in the sandbox.
      final notebook = p.join(project.path, 'a.ipynb');
      File(notebook).writeAsStringSync(
        '{"cells":[],"metadata":{},"nbformat":4,"nbformat_minor":5}',
      );
      final started = await notebooks.start(notebook, python: '');
      expect(started.running, isTrue, reason: started.problem);
      expect(started.confined, isTrue, reason: started.sandbox);
      final events = await notebooks.execute(notebook, 'print(6 * 7)').toList();
      expect(
        events.any((e) => e.type == 'stream' && e.text.contains('42')),
        isTrue,
      );
      expect(events.last.type, 'done');
      final stopped = await notebooks.stop(notebook);
      expect(stopped.running, isFalse);
    },
    timeout: const Timeout(Duration(minutes: 6)),
    skip: run ? null : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_ENV=1',
  );

  /// A folders dataset of two classes, made with the app's Python (Pillow).
  Directory makeDataset() {
    final dir = Directory.systemTemp.createTempSync('mlsdata');
    const script = r"""
import sys, os
from PIL import Image
root = sys.argv[1]
for cls, colour in (("blue", (0, 0, 255)), ("red", (255, 0, 0))):
    os.makedirs(os.path.join(root, cls))
    for i in range(8):
        Image.new("RGB", (32, 32), colour).save(os.path.join(root, cls, f"{i}.png"))
""";
    final made = Process.runSync(env['ML_STUDIO_PYTHON']!, [
      '-c',
      script,
      dir.path,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    return dir;
  }

  test(
    'a dataset outside the project is described, paged and drawn through the host',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      final dataset = makeDataset();
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
        dataset.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'mlstudio.yaml'))
          .writeAsStringSync('version: 1\nname: t\n');
      final host = HostClient.start(library: library!, dataDir: data.path);
      addTearDown(host.close);
      final projects = HostProjects(host)..current = project.path;
      final backend = HostDatasetBackend(host, projects);

      final described = await backend.describe(dataset.path);
      expect(described.format, 'folders');
      expect(described.sampleCount, 16);
      expect([for (final c in described.classes) c.name], ['blue', 'red']);
      expect(described.fingerprint, isNotEmpty);

      final page = await backend.samples(dataset.path, classIndex: 1, limit: 5);
      expect(page.total, 8);
      expect(page.samples, hasLength(5));
      expect(page.samples.first.label, 'red');

      final sample = await backend.sample(
        dataset.path,
        page.samples.first.id,
        maxSide: 32,
      );
      expect(sample.image, isNotEmpty);
      expect(sample.aspectRatio, 1);

      // Without a project in front, it says so rather than guess.
      projects.current = null;
      await expectLater(
        backend.describe(dataset.path),
        throwsA(isA<AppError>()),
      );
    },
    skip:
        library != null &&
            env['ML_STUDIO_PYTHON'] != null &&
            env['ML_STUDIO_RUNTIME'] != null
        ? null
        : 'set ML_STUDIO_BRIDGE, ML_STUDIO_PYTHON and ML_STUDIO_RUNTIME',
  );

  test(
    'a training runs through the host, reports its epochs and makes a model',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      final dataset = makeDataset();
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
        dataset.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'mlstudio.yaml'))
          .writeAsStringSync('version: 1\nname: t\n');
      final host = HostClient.start(library: library!, dataDir: data.path);
      addTearDown(host.close);
      final projects = HostProjects(host)..current = project.path;
      final packages = HostPackagesBackend(host, projects);
      final training = HostTrainingBackend(host, projects);

      // The project's own environment, with what training needs.
      final made = await packages.run('env', envSync, {
        'project': project.path,
        'packages': ['torch', 'torchvision', 'onnx'],
      }).toList();
      expect(
        made.last.status,
        TaskStatus.completed,
        reason: '${made.last.error}',
      );

      final updates = await training.run('t1', {
        'project': project.path,
        'dataset': dataset.path,
        'name': 'colours',
        'model': 'simple_cnn',
        'epochs': 2,
        'batch_size': 8,
        'lr': 0.01,
        'image_size': 32,
        'device': 'cpu',
      }).toList();
      expect(
        updates.last.status,
        TaskStatus.completed,
        reason: '${updates.last.error}',
      );
      expect(updates.where((u) => u.metrics != null), hasLength(2));
      final output = updates.last.output!;
      expect(File(output).existsSync(), isTrue);
      expect(p.isWithin(project.resolveSymbolicLinksSync(), output), isTrue);
    },
    timeout: const Timeout(Duration(minutes: 15)),
    skip:
        library != null &&
            env['ML_STUDIO_TEST_TRAIN'] == '1' &&
            env['ML_STUDIO_PYTHON'] != null
        ? null
        : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_TRAIN=1',
  );

  test(
    'the runtime client reads a model, its graph and tensors, and runs the diagnostics, through the host',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'mlstudio.yaml'))
          .writeAsStringSync('version: 1\nname: t\n');
      final model = p.join(
        env['ML_STUDIO_RUNTIME']!,
        'fixtures',
        'onnx',
        'tiny_cnn.onnx',
      );
      final host = HostClient.start(library: library!, dataDir: data.path);
      addTearDown(host.close);
      final projects = HostProjects(host);
      final worker = WorkerManager(host, projects: projects);
      addTearDown(worker.dispose);

      // The runtime says what it can read, before any project is open.
      await worker.start();
      expect(
        worker.state,
        WorkerState.ready,
        reason: '${worker.error?.message}',
      );
      expect(worker.info!.supportedFormats, contains('onnx'));
      expect(worker.info!.formats.any((f) => f.id == 'onnx'), isTrue);
      final client = worker.client!;

      // A model needs a project, and says so otherwise.
      await expectLater(
        client.inspectArtifact(model),
        throwsA(isA<AppError>()),
      );

      worker.project = project.path;
      final found = await client.inspectArtifact(model);
      expect(found.format, 'onnx');
      expect(found.nodeCount, greaterThan(0));

      final graph =
          jsonDecode(utf8.decode(await client.getGraph(model))) as Map;
      expect(graph, isNotEmpty);

      final overview = await host.call('model_overview', {
        'projectId': await projects.idOf(project.path),
        'path': model,
      }) as Map;
      final tensor = (overview['tensors'] as List).first as Map;
      final slice = await client.readTensorSlice(model, '${tensor['name']}');
      expect(slice.shape, isNotEmpty);
      final stats = await client.getTensorStats(model, '${tensor['name']}');
      expect(stats.elementCount, greaterThan(0));

      final signature = await client.describeModel(model);
      expect(signature.inputs, isNotEmpty);

      final cameras = await client.listCameras();
      expect(cameras.problem, isA<String>());

      // The diagnostics task reports progress and ends completed; leaving the stream early cancels it.
      final updates = await client
          .selfTest(steps: 3, stepSeconds: 0.05)
          .toList();
      expect(updates.last.status, TaskStatus.completed);
      expect(updates.any((u) => u.progress != null), isTrue);

      // Stopping the services is not an error, and they start again when next used.
      await worker.stop();
      expect(worker.state, WorkerState.stopped);
      await worker.start();
      expect(worker.state, WorkerState.ready);
      expect((await worker.client!.inspectArtifact(model)).format, 'onnx');
    },
    skip:
        library != null &&
            env['ML_STUDIO_PYTHON'] != null &&
            env['ML_STUDIO_RUNTIME'] != null
        ? null
        : 'set ML_STUDIO_BRIDGE, ML_STUDIO_PYTHON and ML_STUDIO_RUNTIME',
  );
}
