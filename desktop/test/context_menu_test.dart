import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/components/context_menu.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_explorer.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/training/training_controller.dart';
import 'package:ml_studio_desktop/features/training/training_dialog.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'model_fixture.dart';
import 'notebook_fakes.dart';
import 'support.dart';
import 'tensor_fakes.dart';

class _Datasets implements DatasetRepository {
  final items = <Dataset>[];
  @override
  Future<void> save(Dataset dataset) async => items.add(dataset);
  @override
  Future<List<Dataset>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String datasetId) async =>
      items.removeWhere((d) => d.id == datasetId);
}

class _Runs implements EvaluationRepository {
  final items = <EvaluationRun>[];
  @override
  Future<void> save(EvaluationRun run) async => items.add(run);
  @override
  Future<List<EvaluationRun>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String runId) async =>
      items.removeWhere((r) => r.id == runId);
}

class _Trainings implements TrainingRepository {
  final items = <TrainingRun>[];
  @override
  Future<void> save(TrainingRun run) async {
    items.removeWhere((r) => r.id == run.id);
    items.add(run);
  }

  @override
  Future<List<TrainingRun>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String runId) async =>
      items.removeWhere((r) => r.id == runId);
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

class _EvalBackend implements EvaluationBackend {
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

class _TrainBackend implements TrainingBackend {
  final cancelled = <String>[];
  @override
  bool get ready => true;
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) =>
      const Stream.empty();
  @override
  Future<void> cancel(String taskId) async => cancelled.add(taskId);
}

/// A row of the side pane (the same text may also be a tab or a heading).
Finder inTree(String text) => find.descendant(
  of: find.byType(ProjectExplorer),
  matching: find.text(text),
);

/// An entry of the menu that is open.
Finder inMenu(String text) => find.descendant(
  of: find.byType(PopupMenuItem<VoidCallback>),
  matching: find.text(text),
);

Future<void> rightClick(WidgetTester tester, Finder finder) async {
  await tester.tap(finder, buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a menu drops stray dividers, greys out what cannot be done', (
    tester,
  ) async {
    final chosen = <String>[];
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        Builder(
          builder: (context) => Center(
            child: GestureDetector(
              key: const ValueKey('target'),
              onSecondaryTapUp: (d) =>
                  showContextMenu(context, d.globalPosition, [
                    menuDivider,
                    MenuAction('First', Icons.add, () => chosen.add('first')),
                    menuDivider,
                    menuDivider,
                    MenuAction('Second', Icons.add, null),
                    MenuAction(
                      'Third',
                      Icons.delete_outline_rounded,
                      () => chosen.add('third'),
                      danger: true,
                      shortcut: '⌫',
                    ),
                    menuDivider,
                  ]),
              child: const SizedBox(width: 100, height: 40, child: Text('x')),
            ),
          ),
        ),
      ),
    );
    await rightClick(tester, find.byKey(const ValueKey('target')));
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('⌫'), findsOneWidget);
    expect(find.byType(PopupMenuDivider), findsOneWidget);

    await tester.tap(find.text('Second')); // disabled: nothing happens
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    await tester.tap(find.text('Third'));
    await tester.pumpAndSettle();
    expect(chosen, ['third']);
    expect(find.text('First'), findsNothing); // the menu closed
  });

  testWidgets('rows of the side pane have menus that do their work', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('mls-ctx');
    addTearDown(() => folder.deleteSync(recursive: true));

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
    final datasets = DatasetsController(
      datasetRepository,
      _DatasetBackend(),
      log,
      pickFolder: () async => '/data/pets',
      pickFile: () async => null,
    );
    final evaluations = EvaluationsController(
      _Runs(),
      _EvalBackend(),
      datasets,
      models,
      log,
    );
    final trainBackend = _TrainBackend();
    final trainings = _Trainings();
    final training = TrainingController(
      trainings,
      trainBackend,
      datasets,
      models,
      evaluations,
      log,
    );
    final notebooks = NotebooksController(
      FakeNotebookBackend(),
      log,
      environmentFolder: p.join(folder.path, 'env'),
      store: MemoryNotebookSettings(),
    );

    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => folder.path,
        models: models,
        datasets: datasets,
        evaluations: evaluations,
        training: training,
        notebooks: notebooks,
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: FakeServices().services,
      ),
    );
    await projects.create('Demo', folder.path);
    await tester.pumpAndSettle();
    final project = projects.projects.first;

    // Something of each kind to right-click.
    artifacts.items.add((
      Artifact(
        id: 'm1',
        projectId: project.id,
        displayName: 'resnet.onnx',
        uri: Uri.file(p.join(folder.path, 'resnet.onnx')).toString(),
        format: 'onnx',
        artifactKind: 'complete',
        sizeBytes: 10,
        createdAt: DateTime.utc(2026),
        availabilityStatus: 'available',
      ),
      ModelRecord(
        id: 'r1',
        projectId: project.id,
        artifactId: 'm1',
        name: 'resnet',
        supportLevel: 'full',
        warnings: const [],
        nodeCount: 5,
        createdAt: DateTime.utc(2026),
      ),
    ));
    await models.load(project.id);
    await datasets.add(project, '/data/pets');
    await trainings.save(
      TrainingRun(
        id: 't1',
        projectId: project.id,
        name: 'pets-run',
        architecture: 'simple_cnn',
        datasetId: 'gone',
        datasetName: 'pets',
        status: 'cancelled',
        runDir: p.join(folder.path, 'runs', 'train-t1'),
        configJson: '{}',
        epochs: 3,
        createdAt: DateTime.utc(2026),
      ),
    );
    await training.load(project.id);
    final notebookPath = notebooks.create(project, name: 'Study');
    await tester.pumpAndSettle();
    // The tree reads the folder when it builds.
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => folder.path,
        models: models,
        datasets: datasets,
        evaluations: evaluations,
        training: training,
        notebooks: notebooks,
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: FakeServices().services,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Study.ipynb'), findsWidgets);

    // A model: open it in the playground, evaluate it, remove it.
    await rightClick(tester, inTree('resnet.onnx').first);
    for (final entry in [
      'Open',
      'Evaluate on a dataset…',
      'Copy path',
      'Remove from project…',
    ]) {
      expect(find.text(entry), findsOneWidget, reason: entry);
    }
    expect(
      find.descendant(
        of: find.byType(PopupMenuItem<VoidCallback>),
        matching: find.textContaining('Playground'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Remove from project…'));
    await tester.pumpAndSettle();
    expect(find.text('Remove resnet.onnx?'), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(models.modelsOf(project.id), hasLength(1));
    await rightClick(tester, inTree('resnet.onnx').first);
    await tester.tap(find.text('Remove from project…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-action')));
    await tester.pumpAndSettle();
    expect(models.modelsOf(project.id), isEmpty);

    // A dataset: train on it, evaluate on it (no model left, so greyed).
    await rightClick(tester, inTree('pets').first);
    expect(find.text('Train a model on it…'), findsOneWidget);
    expect(find.text('Evaluate a model on it…'), findsOneWidget);
    await tester.tap(find.text('Train a model on it…'));
    await tester.pumpAndSettle();
    expect(find.byType(TrainingDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // A stopped training run cannot resume without its dataset; it can go.
    await rightClick(tester, inTree('pets-run').first);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Delete run…'), findsOneWidget);
    await tester.tap(find.text('Delete run…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-action')));
    await tester.pumpAndSettle();
    expect(trainings.items, isEmpty);

    // A notebook: duplicate it, then delete the copy.
    await rightClick(tester, inTree('Study.ipynb').first);
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(
      File(p.join(project.rootPath, 'notebooks', 'Study copy.ipynb'))
          .existsSync(),
      isTrue,
    );
    expect(File(notebookPath).existsSync(), isTrue);
    await rightClick(tester, inTree('Study copy.ipynb').first);
    await tester.tap(find.text('Delete…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-action')));
    await tester.pumpAndSettle();
    expect(
      File(p.join(project.rootPath, 'notebooks', 'Study copy.ipynb'))
          .existsSync(),
      isFalse,
    );

    // A folder row of the tree offers to add one.
    await rightClick(tester, inTree('notebooks').first);
    expect(inMenu('New notebook'), findsOneWidget);
    await tester.tap(inMenu('New notebook'));
    await tester.pumpAndSettle();
    expect(
      Directory(p.join(project.rootPath, 'notebooks'))
          .listSync()
          .where((f) => f.path.endsWith('.ipynb'))
          .length,
      2,
    );

    // The project row has the project-wide actions.
    await rightClick(tester, inTree('Demo').first);
    expect(inMenu('Open Overview'), findsOneWidget);
    expect(inMenu('Import model…'), findsOneWidget);
    expect(find.textContaining('Reveal in'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5)); // closes it
    await tester.pumpAndSettle();
  });
}
