import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_dialog.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart';
import 'support.dart';

class _Backend implements EvaluationBackend {
  Map<String, Object?>? configuration;

  @override
  bool get ready => true;
  @override
  Future<ModelSignature> describe(String modelPath) async =>
      sampleSignature(detector: false);
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) {
    this.configuration = configuration;
    return const Stream.empty();
  }

  @override
  Future<void> cancel(String taskId) async {}
}

class _Repository implements EvaluationRepository {
  @override
  Future<void> save(EvaluationRun run) async {}
  @override
  Future<List<EvaluationRun>> list(String projectId) async => [];
  @override
  Future<void> remove(String projectId, String runId) async {}
}

class _Datasets implements DatasetRepository {
  _Datasets(this.items);
  final List<Dataset> items;
  @override
  Future<void> save(Dataset dataset) async {}
  @override
  Future<List<Dataset>> list(String projectId) async => items;
  @override
  Future<void> remove(String projectId, String datasetId) async {}
}

class _DatasetBackend implements DatasetBackend {
  @override
  bool get ready => true;
  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async => DatasetDescription.fromJson({
    'format': 'folders',
    'task': 'classification',
    'fingerprint': 'f',
    'classes': <Object?>[],
    'sample_count': 12,
    'splits': {'train': 8, 'val': 4},
    'problems': <Object?>[],
    'problem_count': 0,
  });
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
  }) async => throw UnimplementedError();
}

class _Store implements PresetsBackend {
  List<Preset> items = [];
  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async => (presets: items, problems: const <String>[]);
  @override
  Future<void> save(String projectId, Preset preset) async =>
      items = [...items, preset.copy()];
  @override
  Future<void> delete(String projectId, String kind, String name) async {}
}

void main() {
  final now = DateTime.utc(2026);
  final project = Project(
    id: 'p',
    name: 'P',
    rootPath: '/p',
    createdAt: now,
    updatedAt: now,
    schemaVersion: 1,
  );
  Dataset dataset(String id, String name) => Dataset(
    id: id,
    projectId: 'p',
    name: name,
    path: '/data/$name',
    format: 'folders',
    task: 'classification',
    sampleCount: 12,
    classCount: 2,
    fingerprint: 'f',
    createdAt: now,
  );
  Artifact model(String id, String name) => Artifact(
    id: id,
    projectId: 'p',
    displayName: name,
    uri: 'file:///models/$name',
    format: 'onnx',
    artifactKind: 'complete',
    sizeBytes: 1,
    createdAt: now,
    availabilityStatus: 'available',
  );

  late _Backend backend;
  late _Store store;
  late PresetsController presets;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend = _Backend();
    final artifacts = MemoryArtifacts();
    for (final (a) in [model('a1', 'resnet.onnx'), model('a2', 'other.onnx')]) {
      artifacts.items.add((
        a,
        ModelRecord(
          id: 'm${a.id}',
          projectId: 'p',
          artifactId: a.id,
          name: a.displayName,
          supportLevel: 'full',
          createdAt: now,
          nodeCount: 1,
        ),
      ));
    }
    final models = ModelsController(artifacts, WorkerManager(null), quietLog());
    await models.load('p');
    final datasets = DatasetsController(
      _Datasets([dataset('d1', 'pets'), dataset('d2', 'cars')]),
      _DatasetBackend(),
      LogStore(),
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    await datasets.load('p');
    final evaluations = EvaluationsController(
      _Repository(),
      backend,
      datasets,
      models,
      LogStore(),
    );
    store = _Store()
      ..items = [
        Preset(
          kind: 'evaluate',
          name: 'cars on other',
          config: {
            'dataset': 'cars',
            'model': '/models/other.onnx',
            'split': 'train',
            'overlap': 0.3,
          },
        ),
        Preset(
          kind: 'evaluate',
          name: 'stranger',
          config: {'dataset': 'nowhere', 'model': '/models/missing.onnx'},
        ),
        Preset(kind: 'train', name: 'for training', config: {'epochs': 3}),
      ];
    presets = PresetsController(store);
    await presets.load('p');
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        EvaluationDialog(
          project: project,
          evaluations: evaluations,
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
    'fills the model, the dataset and the split from a preset, then runs with them',
    (tester) async {
      await open(tester);
      await pick(tester, 'cars on other');
      await tester.tap(find.text('Run'));
      await tester.pumpAndSettle();
      final c = backend.configuration!;
      expect(c['model'], '/models/other.onnx');
      expect(c['dataset'], '/data/cars');
      expect(
        c['split'],
        'train',
        reason: 'the preset asked for it, not the dialog’s own choice of val',
      );
      expect(c['overlap'], 0.3);
    },
  );

  testWidgets('offers only evaluation presets', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('preset-pick')));
    await tester.pumpAndSettle();
    expect(find.text('cars on other'), findsWidgets);
    expect(find.text('for training'), findsNothing);
  });

  testWidgets('says what the project does not have', (tester) async {
    await open(tester);
    await pick(tester, 'stranger');
    expect(
      find.textContaining('“nowhere” is not in this project'),
      findsOneWidget,
    );
    expect(find.textContaining('model is not in this project'), findsOneWidget);
  });

  testWidgets('saves the form as a preset', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('preset-save-as')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'mine');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rename-confirm')));
    await tester.pumpAndSettle();
    final saved = store.items.firstWhere((p) => p.name == 'mine');
    expect(saved.kind, 'evaluate');
    expect(saved.config['dataset'], 'pets');
    expect(saved.config['model'], '/models/resnet.onnx');
    expect(saved.config['overlap'], 0.45);
  });
}
