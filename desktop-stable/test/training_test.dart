import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/charts.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/training/training_controller.dart';
import 'package:ml_studio_desktop/features/training/training_dialog.dart';
import 'package:ml_studio_desktop/features/training/training_list.dart';
import 'package:ml_studio_desktop/features/training/training_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';
import 'tensor_fakes.dart';

const _rows = [
  {
    'epoch': 1,
    'epochs': 2,
    'train_loss': 0.9,
    'train_acc': 0.5,
    'val_loss': 0.8,
    'val_acc': 0.6,
    'seconds': 2.0,
  },
  {
    'epoch': 2,
    'epochs': 2,
    'train_loss': 0.4,
    'train_acc': 0.8,
    'val_loss': 0.5,
    'val_acc': 0.9,
    'seconds': 2.0,
  },
];

class _Backend implements TrainingBackend {
  Map<String, Object?>? configuration;
  String? taskId;
  final cancelled = <String>[];
  final discarded = <String>[];
  String? folder;
  Stream<TaskUpdate> Function()? script;

  @override
  bool get ready => true;

  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) {
    this.taskId = taskId;
    this.configuration = configuration;
    return script?.call() ??
        Stream.fromIterable([
          const TaskUpdate(log: 'Training on cpu.'),
          TaskUpdate(metrics: {..._rows[0]}),
          const TaskUpdate(progress: 0.5),
          TaskUpdate(metrics: {..._rows[1]}),
          const TaskUpdate(
            status: TaskStatus.completed,
            output: '/p/artifacts/models/pets-net.onnx',
            details: {'best_epoch': 2, 'best_val_acc': 0.9},
          ),
        ]);
  }

  @override
  Future<void> cancel(String taskId) async => cancelled.add(taskId);

  @override
  Future<String?> folderOf(String project, String appTask) async => folder;
  @override
  Future<void> discard(String project, String appTask) async =>
      discarded.add(appTask);
}

class _Repository implements TrainingRepository {
  final items = <String, TrainingRun>{};

  @override
  Future<void> save(TrainingRun run) async => items[run.id] = run;

  @override
  Future<List<TrainingRun>> list(String projectId) async => [...items.values];

  @override
  Future<void> remove(String projectId, String runId) async =>
      items.remove(runId);
}

class _Datasets implements DatasetBackend {
  @override
  bool get ready => true;

  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async => DatasetDescription.fromJson(
    jsonDecode(
      '{"format": "folders", "task": "classification", "fingerprint": "f",'
      ' "classes": [], "sample_count": 4, "box_count": 0,'
      ' "unlabelled_count": 0, "splits": {"train": 3, "val": 1},'
      ' "problems": [], "problem_count": 0, "notes": []}',
    ) as Map<String, dynamic>,
  );

  @override
  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 60,
  }) async => const SamplePage(0, []);

  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) async => SampleDetail.fromJson(const {'name': 'x'}, Uint8List(0));
}

class _NoDatasets implements DatasetRepository {
  _NoDatasets(this.items);
  final List<Dataset> items;
  @override
  Future<void> save(Dataset dataset) async {}
  @override
  Future<List<Dataset>> list(String projectId) async => items;
  @override
  Future<void> remove(String projectId, String datasetId) async {}
}

void main() {
  final project = Project(
    id: 'p',
    name: 'P',
    rootPath: '/p',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    schemaVersion: 1,
  );
  final dataset = Dataset(
    id: 'd',
    projectId: 'p',
    name: 'pets',
    path: '/data/pets',
    format: 'folders',
    task: 'classification',
    sampleCount: 4,
    classCount: 2,
    fingerprint: 'f',
    createdAt: DateTime.utc(2026),
  );

  late _Backend backend;
  late _Repository repository;
  late FakeModelBackend modelBackend;
  late ModelsController models;
  late DatasetsController datasets;
  late TrainingController training;

  Future<void> build() async {
    backend = _Backend();
    repository = _Repository();
    modelBackend = FakeModelBackend()
      ..inspection = inspectionOf('onnx', 'complete', nodes: 5);
    models = ModelsController(
      MemoryArtifacts(),
      WorkerManager(null),
      quietLog(),
      backend: modelBackend,
    );
    datasets = DatasetsController(
      _NoDatasets([dataset]),
      _Datasets(),
      LogStore(),
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    await datasets.load('p');
    training = TrainingController(
      repository,
      backend,
      datasets,
      models,
      null,
      LogStore(),
      readFile: (path) async {
        if (path.endsWith('metrics.jsonl')) {
          return _rows.map(jsonEncode).join('\n');
        }
        throw StateError('no such file');
      },
    );
  }

  const settings = TrainingSettings(
    name: 'pets-net',
    architecture: 'simple_cnn',
    epochs: 2,
    batchSize: 8,
    learningRate: 0.01,
    imageSize: 32,
    device: 'cpu',
    evaluateAfter: false,
  );

  test('a run is configured, followed and its model added', () async {
    await build();
    await training.start(project, dataset: dataset, settings: settings);

    final run = repository.items.values.single;
    expect(run.status, 'completed');
    expect(run.bestEpoch, 2);
    expect(run.bestValAcc, 0.9);
    expect(run.modelName, 'pets-net.onnx');
    expect(run.error, isNull);

    final config = backend.configuration!;
    expect(config['dataset'], '/data/pets');
    expect(config['run_dir'], '/p/runs/train-${run.id}');
    expect(config['output_dir'], '/p/models');
    expect(config['model'], 'simple_cnn');
    expect(config['epochs'], 2);
    expect(config['lr'], 0.01);
    expect(config['image_size'], 32);
    expect(config['augment'], {'flip': true, 'color': false});
    expect(config.containsKey('weights'), isFalse);
    expect(config.containsKey('resume'), isFalse);

    expect(modelBackend.inspected, ['/p/artifacts/models/pets-net.onnx']);
    expect(models.modelsOf('p')!.single.$1.displayName, 'pets-net.onnx');
    expect(training.live, isEmpty);
    expect(await training.metricsOf(run), hasLength(2));
  });

  test(
    'the curves are read from the folder the host kept the run in',
    () async {
      await build();
      backend.script = () => Stream.fromIterable(const [
        TaskUpdate(runDir: '/p/runs/run-1'),
        TaskUpdate(status: TaskStatus.failed, error: 'Stopped early.'),
      ]);
      await training.start(project, dataset: dataset, settings: settings);
      expect(repository.items.values.single.runDir, '/p/runs/run-1');
    },
  );

  test('a run saved with a folder never made finds the host folder', () async {
    await build();
    await training.start(project, dataset: dataset, settings: settings);
    final id = repository.items.keys.single;
    backend.folder = '/p/runs/run-9';
    await training.load('p');
    expect(repository.items[id]!.runDir, '/p/runs/run-9');
  });

  test('deleting a run deletes what the host kept of it', () async {
    await build();
    await training.start(project, dataset: dataset, settings: settings);
    final run = repository.items.values.single;
    await training.remove(project, run);
    expect(backend.discarded, [run.id]);
  });

  test('failure, stopping and a lost worker are recorded', () async {
    await build();
    backend.script = () => Stream.fromIterable(const [
      TaskUpdate(status: TaskStatus.failed, error: 'The loss became nan.'),
    ]);
    await training.start(project, dataset: dataset, settings: settings);
    expect(repository.items.values.single.status, 'failed');
    expect(repository.items.values.single.error, 'The loss became nan.');

    backend.script = () =>
        Stream.fromIterable(const [TaskUpdate(status: TaskStatus.cancelled)]);
    await training.start(project, dataset: dataset, settings: settings);
    final stopped = repository.items.values.firstWhere(
      (r) => r.status == 'cancelled',
    );
    expect(stopped.resumable, isTrue);

    backend.script = () =>
        Stream.fromIterable(const [TaskUpdate(progress: 0.1)]);
    await training.start(project, dataset: dataset, settings: settings);
    expect(
      repository.items.values.where((r) => r.status == 'interrupted'),
      hasLength(1),
    );
  });

  test('stop reaches the task, and resume continues the same folder', () async {
    await build();
    final gate = StreamController<TaskUpdate>();
    backend.script = () => gate.stream;
    final running = training.start(
      project,
      dataset: dataset,
      settings: settings,
    );
    await Future<void>.delayed(Duration.zero);
    final id = repository.items.keys.single;
    expect(training.live.containsKey(id), isTrue);
    await training.cancel(id);
    expect(backend.cancelled, [id]);
    gate.add(const TaskUpdate(status: TaskStatus.cancelled));
    await gate.close();
    await running;
    final run = repository.items[id]!;
    expect(run.status, 'cancelled');

    backend.script = null;
    await training.start(
      project,
      dataset: dataset,
      settings: settings,
      resume: run,
    );
    expect(backend.configuration!['resume'], true);
    expect(backend.configuration!['run_dir'], run.runDir);
    expect(repository.items.length, 1);
    expect(repository.items[id]!.status, 'completed');
    expect(backend.taskId, isNot(id)); // a new task, the same folder
  });

  test('a run left "running" by an earlier session is interrupted', () async {
    await build();
    await repository.save(
      TrainingRun(
        id: 'old',
        projectId: 'p',
        name: 'old',
        architecture: 'simple_cnn',
        datasetId: 'd',
        datasetName: 'pets',
        status: 'running',
        runDir: '/p/runs/train-old',
        configJson: '{}',
        epochs: 2,
        createdAt: DateTime.utc(2026),
      ),
    );
    await training.load('p');
    expect(training.runsOf('p')!.single.status, 'interrupted');
  });

  testWidgets('the run view shows progress, curves, epochs and the result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await build();
    await training.start(project, dataset: dataset, settings: settings);
    final id = repository.items.keys.single;

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        TrainingView(
          training: training,
          runId: id,
          project: project,
          onOpenModel: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byType(LineChart), findsNWidgets(2));
    expect(find.textContaining('Added pets-net.onnx'), findsOneWidget);
    expect(find.textContaining('90.0% at epoch 2'), findsOneWidget);
    expect(find.text('Best validation accuracy'), findsOneWidget);
    expect(find.text('90.0%'), findsWidgets);
    expect(find.byKey(const ValueKey('train-repeat')), findsOneWidget);
    expect(find.byKey(const ValueKey('train-cancel')), findsNothing);
  });

  testWidgets('a running run can be stopped; a stopped one resumed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await build();
    final gate = StreamController<TaskUpdate>();
    backend.script = () => gate.stream;
    final running = training.start(
      project,
      dataset: dataset,
      settings: settings,
    );
    await tester.pump();
    final id = repository.items.keys.single;
    gate
      ..add(TaskUpdate(metrics: {..._rows[0]}))
      ..add(const TaskUpdate(progress: 0.5));
    await tester.pump();

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        TrainingView(training: training, runId: id, project: project),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Training'), findsOneWidget);
    expect(find.byKey(const ValueKey('train-progress')), findsOneWidget);
    expect(find.textContaining('epoch 2 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('train-cancel')));
    await tester.pump();
    expect(backend.cancelled, [id]);

    gate.add(const TaskUpdate(status: TaskStatus.cancelled));
    await gate.close();
    await running;
    await tester.pumpAndSettle();
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.byKey(const ValueKey('train-resume')), findsOneWidget);
  });

  testWidgets('the dialog starts a run with what was entered', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await build();
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        TrainingList(
          project: project,
          training: training,
          onOpen: (_) {},
          onRemoved: (_) {},
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('training-new')));
    await tester.pumpAndSettle();
    expect(find.byType(TrainingDialog), findsOneWidget);

    Future<void> type(String key, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(EditableText),
        ),
        text,
      );
    }

    await type('train-name', 'my-model');
    await type('train-epochs', '3');
    await type('train-batch', '16');
    await type('train-rate', '0.05');
    await type('train-size', '64');
    await tester.tap(find.byKey(const ValueKey('train-start')));
    await tester.pumpAndSettle();

    final config = backend.configuration!;
    expect(config['name'], 'my-model');
    expect(config['epochs'], 3);
    expect(config['batch_size'], 16);
    expect(config['lr'], 0.05);
    expect(config['image_size'], 64);
    expect(config['model'], 'resnet18');
  });

  testWidgets('the dialog refuses numbers out of range', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await build();
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        TrainingDialog(project: project, training: training),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('train-epochs')),
        matching: find.byType(EditableText),
      ),
      '0',
    );
    await tester.tap(find.byKey(const ValueKey('train-start')));
    await tester.pumpAndSettle();
    expect(find.text('Epochs: 1 to 1000.'), findsOneWidget);
    expect(backend.configuration, isNull);
  });
  group('presets in the dialog', () {
    late _PresetStore store;
    late PresetsController presets;

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await build();
      store = _PresetStore()
        ..items = [
          Preset(
            kind: 'train',
            name: 'quick',
            config: {
              'dataset': 'pets',
              'model': 'simple_cnn',
              'epochs': 3,
              'batch_size': 16,
              'image_size': 64,
              'lr': 0.05,
              'optimizer': 'sgd',
              'device': 'cpu',
              'augment': {'flip': false, 'color': true},
            },
          ),
          Preset(
            kind: 'train',
            name: 'elsewhere',
            config: {'dataset': 'gone', 'epochs': 7},
          ),
          Preset(kind: 'evaluate', name: 'strict', config: {'confidence': 0.9}),
        ];
      presets = PresetsController(store);
      await presets.load('p');
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          TrainingDialog(
            project: project,
            training: training,
            presets: presets,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(const ValueKey('preset-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'fills the form from a preset, and what is started is what the preset said',
      (tester) async {
        await open(tester);
        await pick(tester, 'quick');
        await tester.tap(find.byKey(const ValueKey('train-start')));
        await tester.pumpAndSettle();
        final config = backend.configuration!;
        expect(config['model'], 'simple_cnn');
        expect(config['epochs'], 3);
        expect(config['batch_size'], 16);
        expect(config['image_size'], 64);
        expect(config['lr'], 0.05);
        expect(config['optimizer'], 'sgd');
        expect(config['device'], 'cpu');
      },
    );

    testWidgets('offers only the presets for training', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('preset-pick')));
      await tester.pumpAndSettle();
      expect(find.text('quick'), findsWidgets);
      expect(find.text('strict'), findsNothing);
    });

    testWidgets(
      'says so when the preset names a dataset this project does not have',
      (tester) async {
        await open(tester);
        await pick(tester, 'elsewhere');
        expect(
          find.textContaining('“gone” is not in this project'),
          findsOneWidget,
        );
      },
    );

    testWidgets('saves what is in the form as a preset', (tester) async {
      await open(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('train-epochs')),
          matching: find.byType(EditableText),
        ),
        '9',
      );
      await tester.tap(find.byKey(const ValueKey('preset-save-as')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'nine epochs');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rename-confirm')));
      await tester.pumpAndSettle();
      final saved = store.items.firstWhere((p) => p.name == 'nine epochs');
      expect(saved.kind, 'train');
      expect(saved.config['epochs'], 9);
      expect(saved.config['dataset'], 'pets');
      expect(saved.config['augment'], {'flip': true, 'color': false});
    });

    testWidgets('will not save a form with a number that is not one', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('train-epochs')),
          matching: find.byType(EditableText),
        ),
        '0',
      );
      await tester.tap(find.byKey(const ValueKey('preset-save-as')));
      await tester.pumpAndSettle();
      expect(find.text('Epochs: 1 to 1000.'), findsOneWidget);
      expect(store.items.where((p) => p.name == 'nine epochs'), isEmpty);
    });
  });
}

class _PresetStore implements PresetsBackend {
  List<Preset> items = [];

  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async =>
      (presets: [for (final p in items) p.copy()], problems: const <String>[]);
  @override
  Future<void> save(String projectId, Preset preset) async {
    items = [
      for (final p in items)
        if (!(p.kind == preset.kind && p.name == preset.name)) p,
      preset.copy(),
    ];
  }

  @override
  Future<void> delete(String projectId, String kind, String name) async {
    items = [
      for (final p in items)
        if (!(p.kind == kind && p.name == name)) p,
    ];
  }
}
