import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/models/model_backend.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_backend.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/packages/packages_backend.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:path/path.dart' as p;

/// The app's notebook and package backends against the real Rust host (through
/// its C interface), the real runtime, `uv` and a real kernel in the sandbox.
/// Needs ML_STUDIO_BRIDGE, ML_STUDIO_PYTHON and ML_STUDIO_RUNTIME, `uv` on the
/// PATH and the network (or uv's cache): set ML_STUDIO_TEST_ENV=1 to run it.
void main() {
  packagedAppTests();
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
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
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
      // A folder of sample data mounted by name is written in the project file and reaches the notebook.
      final samples = Directory.systemTemp.createTempSync('mlssamples');
      addTearDown(() => samples.deleteSync(recursive: true));
      File(p.join(samples.path, 'a.txt')).writeAsStringSync('hello');
      await host.call('directory_mount', {
        'projectId': await projects.idOf(project.path),
        'path': samples.path,
        'name': 'samples',
      });
      expect(
        File(p.join(project.path, 'projectspec.json')).readAsStringSync(),
        allOf(contains('"mounts"'), contains('"dir"'), contains(samples.path)),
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
      final mounted = await notebooks
          .execute(
            notebook,
            'import os, json\n'
            'd = json.loads(os.environ["MLSTUDIO_DIRECTORIES"])["samples"]\n'
            'print(sorted(os.listdir(d)))',
          )
          .toList();
      expect(
        mounted.any((e) => e.type == 'stream' && e.text.contains("['a.txt']")),
        isTrue,
        reason: mounted.map((e) => e.json).join(' '),
      );
      final stopped = await notebooks.stop(notebook);
      expect(stopped.running, isFalse);
    },
    timeout: const Timeout(Duration(minutes: 6)),
    skip: run ? null : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_ENV=1',
  );

  test(
    'a project with no Python gets its environment when a notebook first runs',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projects = HostProjects(host);
      final packages = HostPackagesBackend(host, projects);
      final notebooks = HostNotebookBackend(host, projects);
      expect(Directory(p.join(project.path, '.venv')).existsSync(), isFalse);

      final notebook = p.join(project.path, 'a.ipynb');
      File(notebook).writeAsStringSync(
        '{"cells":[],"metadata":{},"nbformat":4,"nbformat_minor":5}',
      );
      // Nobody makes the environment: starting the notebook does.
      final started = await notebooks.start(notebook, python: '');
      expect(started.running, isTrue, reason: started.problem);
      final events = await notebooks
          .execute(notebook, 'import sys; print(sys.prefix)')
          .toList();
      final printed = events
          .where((e) => e.type == 'stream')
          .map((e) => e.text)
          .join();
      expect(Directory(p.join(project.path, '.venv')).existsSync(), isTrue);
      expect(
        Directory(printed.trim()).resolveSymbolicLinksSync(),
        Directory(p.join(project.path, '.venv')).resolveSymbolicLinksSync(),
      );
      final listed = await packages.run('1', envList, {
        'project': project.path,
      }).toList();
      expect(listed.single.details!['ready'], isTrue);
      final missing = await notebooks
          .execute(notebook, 'import tabulate')
          .toList();
      expect(
        missing.any((e) => e.type == 'error'),
        isTrue,
        reason: 'it is not installed yet',
      );
      // A package written into the project's own file is installed when code next runs, without being asked for.
      final spec = File(p.join(project.path, 'pyproject.toml'));
      expect(spec.readAsStringSync(), contains('dependencies = ['));
      spec.writeAsStringSync(
        spec.readAsStringSync().replaceFirst(
          'dependencies = [',
          'dependencies = [\n    "tabulate",',
        ),
      );
      final before = await notebooks
          .execute(notebook, 'import tabulate; print(tabulate.__version__)')
          .toList();
      expect(
        before.any((e) => e.type == 'stream' && e.text.trim().isNotEmpty),
        isTrue,
        reason: before.map((e) => e.json).join(' '),
      );
      await notebooks.stop(notebook);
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
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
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
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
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
    'a benchmark streams progress and a summary from the runtime, and stops when cancelled',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final model = p.join(
        env['ML_STUDIO_RUNTIME']!,
        'fixtures',
        'onnx',
        'tiny_cnn.onnx',
      );
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projects = HostProjects(host);
      final worker = WorkerManager(host, projects: projects);
      addTearDown(worker.dispose);
      await worker.start();
      worker.project = project.path;
      final client = worker.client!;

      final events = await client
          .benchmark(model, 'tensors', {}, warmup: 2, iterations: 6)
          .toList();
      final progress = events.where((e) => e.summary == null).toList();
      expect(progress.first.phase, BenchmarkPhase.cold);
      expect(
        progress.where((e) => e.phase == BenchmarkPhase.measure),
        hasLength(6),
      );
      final summary = events.last.summary!;
      expect(summary.iterations, 6);
      expect(summary.coldMs, greaterThan(0));
      expect(summary.latency.p95, greaterThanOrEqualTo(summary.latency.p50));
      expect(summary.latency.p50, greaterThan(0));
      expect(summary.histogram.counts.fold<int>(0, (a, b) => a + b), 6);
      expect(summary.inference, isNotNull);

      // Leaving early stops the runtime: a long benchmark ends at once.
      final seen = <BenchmarkEvent>[];
      final sub = client
          .benchmark(model, 'tensors', {}, warmup: 1, iterations: 5000)
          .listen(seen.add);
      while (seen.length < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await sub.cancel();
      final stopped = seen.length;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen.length, stopped, reason: 'nothing arrives after cancelling');

      // Whole outputs come only when asked, and the same input gives the same numbers.
      final plain = await client.runInference(model, 'tensors', {});
      expect(plain.rawOutputs, isEmpty);
      final first = await client.runInference(model, 'tensors', {
        'raw_outputs': true,
      });
      final second = await client.runInference(model, 'tensors', {
        'raw_outputs': true,
      });
      expect(first.rawOutputs, isNotEmpty);
      final tensor = first.rawOutputs.first;
      expect(tensor.values, isNotNull);
      expect(tensor.values!.length, tensor.shape.fold<int>(1, (a, b) => a * b));
      expect(tensor.values, second.rawOutputs.first.values);

      // A bad request is an error, not a hang.
      await expectLater(
        client.benchmark(model, 'nonsense', {}, iterations: 2).toList(),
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
    'the runtime client reads a model, its graph and tensors, and runs the diagnostics, through the host',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final model = p.join(
        env['ML_STUDIO_RUNTIME']!,
        'fixtures',
        'onnx',
        'tiny_cnn.onnx',
      );
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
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

  test(
    'a file of weights becomes a runnable model through the host',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projects = HostProjects(host)..current = project.path;
      final packages = HostPackagesBackend(host, projects);
      final worker = WorkerManager(host, projects: projects);
      addTearDown(worker.dispose);
      final models = HostModelBackend(worker, host, projects);

      final made = await packages.run('env', envSync, {
        'project': project.path,
        'packages': ['torch', 'torchvision', 'onnx'],
      }).toList();
      expect(
        made.last.status,
        TaskStatus.completed,
        reason: '${made.last.error}',
      );

      // A state dict, as a training leaves it, made with the project's own Python.
      final weights = p.join(project.path, 'runs', 'r1', 'best.pt');
      Directory(p.dirname(weights)).createSync(recursive: true);
      final python = p.join(project.path, '.venv', 'bin', 'python');
      final wrote = Process.runSync(python, [
        '-c',
        'import torch, torchvision, sys; '
            'torch.save(torchvision.models.resnet18(num_classes=3).state_dict(), sys.argv[1])',
        weights,
      ]);
      expect(wrote.exitCode, 0, reason: '${wrote.stderr}');

      final output = await models.weightsToOnnx(
        weights,
        p.join(project.path, 'artifacts', 'models'),
        project: project.path,
        imageSize: 64,
        classNames: ['a', 'b', 'c'],
      );
      expect(File(output).existsSync(), isTrue);
      expect(p.isWithin(project.resolveSymbolicLinksSync(), output), isTrue);
      expect(p.basename(output), 'best.onnx');

      // The runtime reads it as a model and can run it.
      await worker.start();
      worker.project = project.path;
      final inspected = await worker.client!.inspectArtifact(output);
      expect(inspected.format, 'onnx');
      expect((await worker.client!.describeModel(output)).inputs, isNotEmpty);

      // Weights that fit nothing are refused in words, and nothing is made.
      final odd = p.join(project.path, 'odd.pt');
      Process.runSync(python, [
        '-c',
        'import torch, sys; torch.save({"layer.weight": torch.zeros(2, 3)}, sys.argv[1])',
        odd,
      ]);
      await expectLater(
        models.weightsToOnnx(
          odd,
          p.join(project.path, 'artifacts', 'models'),
          project: project.path,
        ),
        throwsA(
          isA<AppError>().having(
            (e) => e.message,
            'message',
            contains('do not fit'),
          ),
        ),
      );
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
    'a workflow made in the app trains a model, scores it, and the project keeps the file',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      final dataset = makeDataset();
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
        dataset.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projects = HostProjects(host)..current = project.path;
      final projectId = await projects.idOf(project.path);
      await host.call('dataset_mount', {
        'projectId': projectId,
        'path': dataset.path,
        'name': 'colours',
      });
      final controller = WorkflowsController(HostWorkflowsBackend(host));
      addTearDown(controller.dispose);

      // Made as the screen makes it: a name, then the steps and their settings.
      expect(await controller.create(projectId, 'first'), isNull);
      final made = controller.workflow(projectId, 'first')!.copy();
      made.steps
        ..clear()
        ..addAll([
          WorkflowStep(
            id: 'train',
            kind: 'train',
            config: {
              ...defaultsFor('train'),
              'dataset': 'colours',
              'name': 'colours',
              'model': 'simple_cnn',
              'epochs': 1,
              'batch_size': 8,
              'image_size': 32,
              'lr': 0.01,
              'device': 'cpu',
            },
          ),
          WorkflowStep(
            id: 'check',
            kind: 'evaluate',
            needs: ['train'],
            config: {
              ...defaultsFor('evaluate'),
              'dataset': 'colours',
              'model': {'from': 'train'},
            },
          ),
        ]);
      expect(await controller.save(projectId, made), isNull);
      // The definition is a JSON file of the project; nothing else is needed to keep it.
      final file = File(p.join(project.path, 'workflows', 'first.json'));
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('"from"'));

      await controller.load(projectId);
      expect(controller.workflow(projectId, 'first')!.sameAs(made), isTrue);
      expect(await controller.start(projectId, 'first'), isNull);

      // Follow it as the screen does: the host announces changes, and the runs are read again.
      for (var i = 0; i < 360; i++) {
        final runs = controller.runsOf(projectId, 'first');
        if (runs.isNotEmpty && !runs.first.running) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await controller.refreshRuns(projectId);
      }
      final run = controller.runsOf(projectId, 'first').first;
      final report = run.steps
          .map((s) => '${s.id}: ${s.status} ${s.error ?? ''}')
          .join('; ');
      expect(run.status, 'completed', reason: report);
      expect(run.steps.map((s) => s.status), [
        'completed',
        'completed',
      ], reason: report);
      expect(run.steps.first.output, endsWith('.onnx'));
      expect(File(run.steps.first.output!).existsSync(), isTrue);
      expect(run.steps.last.output, endsWith('.json'));

      expect(await controller.remove(projectId, 'first'), isNull);
      expect(file.existsSync(), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 20)),
    skip:
        library != null &&
            env['ML_STUDIO_TEST_TRAIN'] == '1' &&
            env['ML_STUDIO_PYTHON'] != null
        ? null
        : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_TRAIN=1',
  );

  test(
    'presets and mounts made in the app are files of the project and survive being read again',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      final samples = Directory.systemTemp.createTempSync('mlssamples');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
        samples.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projectId = await HostProjects(host).idOf(project.path);

      // A preset: made, filled in as the panel fills it in, renamed, and read back.
      final presets = PresetsController(HostPresetsBackend(host));
      expect(
        await presets.create(projectId, 'train', 'fast', defaultsFor('train')),
        isNull,
      );
      final preset = presets.preset(projectId, 'train', 'fast')!.copy()
        ..description = 'A quick try'
        ..config['epochs'] = 2;
      expect(await presets.save(projectId, preset), isNull);
      final renamed = Preset(
        kind: 'train',
        name: 'quicker',
        description: preset.description,
        config: preset.config,
      );
      expect(await presets.save(projectId, renamed, replacing: 'fast'), isNull);
      final file = File(
        p.join(project.path, 'workflows', 'presets', 'train', 'quicker.json'),
      );
      expect(file.existsSync(), isTrue);
      expect(
        File(p.join(project.path, 'workflows', 'presets', 'train', 'fast.json'))
            .existsSync(),
        isFalse,
      );
      final again = PresetsController(HostPresetsBackend(host));
      await again.load(projectId);
      expect(again.presetsOf(projectId).single.config['epochs'], 2);
      expect(again.presetsOf(projectId).single.description, 'A quick try');
      expect(
        await presets.save(projectId, Preset(kind: 'train', name: 'bad/name')),
        isNotNull,
      );
      expect(
        await presets.remove(projectId, again.presetsOf(projectId).single),
        isNull,
      );
      expect(file.existsSync(), isFalse);

      // A folder for notebooks: mounted by the project editor's call, listed, removed.
      await host.call('directory_mount', {
        'projectId': projectId,
        'path': samples.path,
        'name': 'samples',
      });
      final mounted =
          await host.call('directory_mounts', {'projectId': projectId}) as List;
      expect((mounted.single as Map)['name'], 'samples');
      expect(
        File(p.join(project.path, 'projectspec.json')).readAsStringSync(),
        contains(samples.path),
      );
      await host.call('directory_unmount', {
        'projectId': projectId,
        'name': 'samples',
      });
      expect(
        await host.call('directory_mounts', {'projectId': projectId}) as List,
        isEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: run ? null : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_ENV=1',
  );

  test(
    'a run installs the packages it imports into the project before it starts',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final project = Directory.systemTemp.createTempSync('mlsproj');
      addTearDown(() {
        data.deleteSync(recursive: true);
        project.deleteSync(recursive: true);
      });
      File(p.join(project.path, 'projectspec.json'))
          .writeAsStringSync('{"version": 1, "name": "t"}');
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: env['ML_STUDIO_TEST_RESOURCES'],
      );
      addTearDown(host.close);
      final projects = HostProjects(host);
      final packages = HostPackagesBackend(host, projects);
      final projectId = await projects.idOf(project.path);
      final source = File(p.join(project.path, 'm.pkl'))
        ..writeAsBytesSync([0x80, 0x04, 0x4e, 0x2e]);

      // No environment and no numpy: starting a load makes the environment and installs numpy, unasked.
      final started = (await host.call('run_start', {
        'start': {
          'projectId': projectId,
          'kind': 'load',
          'name': 'load',
          'config': {'source': source.path, 'consent': true},
        },
      }) as Map);
      final names = [
        for (final item
            in (await packages.run('1', envList, {
                  'project': project.path,
                }).toList()).last.details!['packages']
                as List)
          (item as Map)['name'].toString().toLowerCase(),
      ];
      expect(
        names,
        contains('numpy'),
        reason: 'installed by the run: ${started['id']}',
      );
    },
    timeout: const Timeout(Duration(minutes: 6)),
    skip: run ? null : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_ENV=1',
  );
}

/// What a packaged app does: nothing is told where anything is. The host finds the runtime's native executable and the
/// runtime's source in the resources the build put into the app. Needs ML_STUDIO_BRIDGE (the app's own library) and
/// ML_STUDIO_TEST_RESOURCES (the folder holding `service/` and `runtime/`), and none of ML_STUDIO_PYTHON,
/// ML_STUDIO_SERVICE and ML_STUDIO_RUNTIME, which would win.
void packagedAppTests() {
  final env = Platform.environment;
  final library = env['ML_STUDIO_BRIDGE'];
  final resources = env['ML_STUDIO_TEST_RESOURCES'];
  final ready =
      library != null &&
      resources != null &&
      env['ML_STUDIO_PYTHON'] == null &&
      env['ML_STUDIO_SERVICE'] == null &&
      env['ML_STUDIO_RUNTIME'] == null;
  test(
    "the runtime's executable and source are found in the bundle and serve",
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      addTearDown(() => data.deleteSync(recursive: true));
      final host = HostClient.start(
        library: library!,
        dataDir: data.path,
        resources: resources,
      );
      addTearDown(host.close);
      final worker = WorkerManager(host, projects: HostProjects(host));
      addTearDown(worker.dispose);
      await worker.start();
      expect(
        worker.state,
        WorkerState.ready,
        reason: '${worker.error?.message}',
      );
      expect(worker.info!.supportedFormats, contains('onnx'));
      // What answered is the native executable from the bundle, not a Python running source.
      expect(
        worker.info!.pythonExecutable,
        endsWith(p.join('service', 'mlstudio-service')),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: ready ? null : 'set ML_STUDIO_BRIDGE and ML_STUDIO_TEST_RESOURCES, and unset ML_STUDIO_PYTHON, ML_STUDIO_SERVICE and ML_STUDIO_RUNTIME',
  );
}
