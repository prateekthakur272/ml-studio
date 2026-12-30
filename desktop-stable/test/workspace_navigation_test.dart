import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'model_fixture.dart';
import 'support.dart';
import 'tensor_fakes.dart';

class _Datasets implements DatasetRepository {
  final items = <Dataset>[];
  @override
  Future<void> save(Dataset dataset) async => items.add(dataset);
  @override
  Future<List<Dataset>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String datasetId) async {}
}

class _Runs implements EvaluationRepository {
  final items = <EvaluationRun>[];
  @override
  Future<void> save(EvaluationRun run) async => items.add(run);
  @override
  Future<List<EvaluationRun>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String runId) async {}
}

class _NoDatasets implements DatasetBackend {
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
    'splits': {'train': 12},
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

class _NoEvaluations implements EvaluationBackend {
  @override
  bool get ready => true;
  @override
  Future<ModelSignature> describe(String modelPath) async =>
      throw UnimplementedError();
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) =>
      const Stream.empty();
  @override
  Future<void> cancel(String taskId) async {}
}

void main() {
  testWidgets(
    'datasets and evaluations are in the explorer, with ways to add them',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = quietLog();
      final worker = WorkerManager(null);
      final projects = ProjectsController(MemoryProjects(), log);
      await projects.load();
      final artifacts = MemoryArtifacts();
      final models = ModelsController(
        artifacts,
        worker,
        log,
        backend: FakeModelBackend(graph: sampleBytes()),
      );
      final datasetRepository = _Datasets();
      var picked = 0;
      final datasets = DatasetsController(
        datasetRepository,
        _NoDatasets(),
        log,
        pickFolder: () async {
          picked++;
          return '/data/pets';
        },
        pickFile: () async => null,
      );
      final runs = _Runs();
      final evaluations = EvaluationsController(
        runs,
        _NoEvaluations(),
        datasets,
        models,
        log,
        readFile: (_) async => jsonEncode({'metrics': {}}),
      );
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work',
          models: models,
          datasets: datasets,
          evaluations: evaluations,
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
        ),
      );
      await projects.create('Demo', '/work');
      await tester.pumpAndSettle();

      // Everything the project holds is in the pane, with a line to add the first of it.
      expect(find.text('MODELS'), findsOneWidget);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.text('EXPERIMENTS'), findsOneWidget);
      Finder inPane(String text) => find.descendant(
        of: find.byType(ProjectPane),
        matching: find.text(text),
      );
      expect(inPane('Add a dataset'), findsOneWidget);
      expect(inPane('Run a training or an evaluation'), findsOneWidget);

      // The plus beside datasets asks how, then adds and shows it in the tree.
      await tester.tap(find.byTooltip('Add dataset'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-dataset-folder')));
      await tester.pumpAndSettle();
      expect(picked, 1);
      expect(find.text('pets'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(ProjectPane),
          matching: find.text('Add a dataset'),
        ),
        findsNothing,
      );

      // Choosing it opens its tab from the explorer.
      await tester.tap(find.text('pets').first);
      await tester.pumpAndSettle();
      expect(find.text('Statistics'), findsOneWidget);
      expect(find.text('Samples'), findsWidgets);
    },
  );
}
