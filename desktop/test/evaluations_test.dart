import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_list.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_view.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';
import 'tensor_fakes.dart';

const _result = {
  'task': 'classification',
  'split': '',
  'evaluated': 4,
  'skipped': 0,
  'duration_s': 1.5,
  'notes': <String>[],
  'metrics': {'accuracy': 0.75, 'f1': 0.7},
  'classes': [
    {'name': 'cat', 'support': 2, 'precision': 1.0, 'recall': 0.5, 'f1': 0.66},
  ],
  'confusion': {
    'labels': ['cat', 'dog'],
    'matrix': [
      [1, 1],
      [0, 2],
    ],
  },
  'pr_curves': [
    {
      'name': 'cat',
      'points': [
        [0.5, 1.0],
      ],
    },
  ],
  'confidence': {
    'correct': [0, 3],
    'wrong': [1, 0],
  },
  'calibration': [
    [0.8, 0.75, 4],
  ],
  'samples': [
    {
      'id': 1,
      'truth': 'cat',
      'predicted': 'dog',
      'confidence': 0.6,
      'correct': false,
    },
  ],
};

class _Backend implements EvaluationBackend {
  Map<String, Object?>? configuration;

  @override
  bool get ready => true;

  @override
  Future<ModelSignature> describe(String modelPath) async =>
      throw UnimplementedError();

  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) {
    this.configuration = configuration;
    return Stream.fromIterable(const [
      TaskUpdate(progress: 0.5),
      TaskUpdate(status: TaskStatus.completed),
    ]);
  }

  @override
  Future<void> cancel(String taskId) async {}
}

class _Repository implements EvaluationRepository {
  final items = <String, EvaluationRun>{};

  @override
  Future<void> save(EvaluationRun run) async => items[run.id] = run;

  @override
  Future<List<EvaluationRun>> list(String projectId) async => [...items.values];

  @override
  Future<void> remove(String projectId, String runId) async =>
      items.remove(runId);
}

class _UnusedDatasets extends Fake implements DatasetBackend {}

class _NoDatasets implements DatasetRepository {
  @override
  Future<void> save(Dataset dataset) async {}
  @override
  Future<List<Dataset>> list(String projectId) async => [];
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
  final model = Artifact(
    id: 'm',
    projectId: 'p',
    displayName: 'net.onnx',
    uri: 'file:///models/net.onnx',
    format: 'onnx',
    artifactKind: 'complete',
    sizeBytes: 1,
    createdAt: DateTime.utc(2026),
    availabilityStatus: 'available',
  );

  testWidgets('a run is saved, listed and reported with its charts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = _Backend();
    final repository = _Repository();
    final evaluations = EvaluationsController(
      repository,
      backend,
      DatasetsController(
        _NoDatasets(),
        _UnusedDatasets(),
        LogStore(),
        pickFolder: () async => null,
        pickFile: () async => null,
      ),
      ModelsController(
        MemoryArtifacts(),
        WorkerManager(null),
        quietLog(),
        backend: FakeModelBackend(),
      ),
      LogStore(),
      readFile: (_) async => jsonEncode(_result),
    );
    await evaluations.start(
      project,
      dataset: dataset,
      model: model,
      split: '',
      options: const {'resize': 'crop'},
      confidence: 0.4,
      overlap: 0.6,
    );
    final run = repository.items.values.single;
    expect(run.status, 'completed');
    expect(backend.configuration!['model'], '/models/net.onnx');
    expect(backend.configuration!['output'], run.resultPath);
    expect(backend.configuration!['confidence'], 0.4);
    expect(backend.configuration!['overlap'], 0.6);

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        EvaluationList(
          project: project,
          evaluations: evaluations,
          onOpen: (_) {},
          onCompare: (_) {},
          onRemoved: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('accuracy 75.0%'), findsOneWidget);

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        EvaluationView(evaluations: evaluations, run: run),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('75.0%'), findsOneWidget);
    await tester.tap(find.text('Charts'));
    await tester.pumpAndSettle();
    expect(find.text('Confusion matrix'), findsOneWidget);
    expect(find.text('Precision and recall'), findsOneWidget);
    await tester.tap(find.text('Samples'));
    await tester.pumpAndSettle();
    expect(find.textContaining('truth cat · predicted dog'), findsOneWidget);

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        CompareView(evaluations: evaluations, runs: [run, run]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scores'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
