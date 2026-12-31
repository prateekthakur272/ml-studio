import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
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
  final discarded = <String>[];
  String? folder;
  @override
  bool get ready => true;
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) =>
      const Stream.empty();
  @override
  Future<void> cancel(String taskId) async => cancelled.add(taskId);

  @override
  Future<String?> folderOf(String project, String appTask) async => folder;
  @override
  Future<void> discard(String project, String appTask) async =>
      discarded.add(appTask);
}

/// A row of the side pane (the same text may also be a tab or a heading).
Finder inTree(String text) =>
    find.descendant(of: find.byType(ProjectPane), matching: find.text(text));

/// An entry of the menu that is open.
Finder inMenu(String text) =>
    find.descendant(of: find.byType(ContextMenuRow), matching: find.text(text));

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
              onSecondaryTapUp: (d) => showContextMenu(
                context,
                d.globalPosition,
                title: 'resnet.onnx',
                [
                  menuDivider,
                  MenuAction('First', Icons.add, () => chosen.add('first')),
                  menuDivider,
                  menuDivider,
                  MenuAction(
                    'Second',
                    Icons.add,
                    null,
                    note: 'needs a dataset',
                  ),
                  MenuAction(
                    'Third',
                    Icons.delete_outline_rounded,
                    () => chosen.add('third'),
                    danger: true,
                    shortcut: '⌫',
                  ),
                  menuDivider,
                ],
              ),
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
    expect(find.text('resnet.onnx'), findsOneWidget); // what was clicked
    expect(find.text('needs a dataset'), findsOneWidget); // why it is grey
    expect(find.byType(ContextMenuDivider), findsOneWidget);

    await tester.tap(find.text('Second')); // disabled: nothing happens
    await tester.pumpAndSettle();
    expect(chosen, isEmpty);
    await tester.tap(find.text('Third'));
    await tester.pumpAndSettle();
    expect(chosen, ['third']);
    expect(find.text('First'), findsNothing); // the menu closed
  });

  testWidgets('a recent project on the start screen can be renamed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    final worker = WorkerManager(null);
    final repository = MemoryProjects();
    final projects = ProjectsController(repository, log);
    await repository.register('/work/street');
    await projects.load();
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => '/work',
        models: ModelsController(
          MemoryArtifacts(),
          worker,
          log,
          backend: FakeModelBackend(graph: sampleBytes()),
        ),
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: FakeServices().services,
      ),
    );
    await tester.pumpAndSettle();
    await rightClick(tester, find.text('street').first);
    expect(inMenu('Open'), findsOneWidget);
    expect(inMenu('Copy path'), findsOneWidget);
    expect(inMenu('Remove from the list…'), findsOneWidget);
    await tester.tap(inMenu('Rename…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rename-field')),
      'Street scenes',
    );
    await tester.tap(find.byKey(const ValueKey('rename-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Street scenes'), findsOneWidget);
    expect(find.text('street'), findsNothing);
    expect(projects.activeProject, isNull); // renaming does not open it
  });

  testWidgets('rows of the side pane have menus that do their work', (
    tester,
  ) async {
    // As on Windows, where shortcuts are handled in the window: on macOS the
    // native menu bar takes them, which a test cannot press.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _sidePaneMenus(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Future<void> _sidePaneMenus(WidgetTester tester) async {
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
  var notebookPath = notebooks.create(project, name: 'Study');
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
  expect(find.text('Study'), findsWidgets);

  // A model: open it in the playground, evaluate it, remove it.
  // A model is named in the pane without its file extension.
  await rightClick(tester, inTree('resnet').first);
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
      of: find.byType(ContextMenuRow),
      matching: find.textContaining('Playground'),
    ),
    findsOneWidget,
  );
  // Rename it: the label changes, the file does not.
  await tester.tap(find.text('Rename…'));
  await tester.pumpAndSettle();
  expect(find.text('Rename model'), findsOneWidget);
  expect(find.textContaining('keeps its name'), findsOneWidget);
  await tester.enterText(find.byKey(const ValueKey('rename-field')), '   ');
  await tester.tap(find.byKey(const ValueKey('rename-confirm')));
  await tester.pumpAndSettle();
  expect(find.text('Give the model a name.'), findsOneWidget);
  await tester.enterText(
    find.byKey(const ValueKey('rename-field')),
    'Pets model',
  );
  await tester.tap(find.byKey(const ValueKey('rename-confirm')));
  await tester.pumpAndSettle();
  expect(find.text('Rename model'), findsNothing);
  expect(inTree('Pets model'), findsWidgets);
  expect(inTree('resnet'), findsNothing);
  expect(models.modelsOf(project.id)!.single.$1.uri, endsWith('resnet.onnx'));

  await rightClick(tester, inTree('Pets model').first);
  await tester.tap(find.text('Remove from project…'));
  await tester.pumpAndSettle();
  expect(find.text('Remove Pets model?'), findsOneWidget);
  await tester.tap(find.text('Keep'));
  await tester.pumpAndSettle();
  expect(models.modelsOf(project.id), hasLength(1));
  await rightClick(tester, inTree('Pets model').first);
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

  // A notebook: rename it (with problems on the way), duplicate, delete.
  await rightClick(tester, inTree('Study').first);
  await tester.tap(inMenu('Rename…'));
  await tester.pumpAndSettle();
  expect(find.text('Rename notebook'), findsOneWidget);
  Future<void> rename(String name) async {
    await tester.enterText(find.byKey(const ValueKey('rename-field')), name);
    await tester.tap(find.byKey(const ValueKey('rename-confirm')));
    await tester.pumpAndSettle();
  }

  await rename('bad/name');
  expect(find.textContaining('cannot contain'), findsOneWidget);
  await rename('');
  expect(find.text('Give the notebook a name.'), findsOneWidget);
  await rename('Renamed');
  expect(find.text('Rename notebook'), findsNothing);
  expect(File(notebookPath).existsSync(), isFalse);
  notebookPath = p.join(project.rootPath, 'notebooks', 'Renamed.ipynb');
  expect(File(notebookPath).existsSync(), isTrue);
  expect(inTree('Renamed'), findsWidgets);
  expect(inTree('Study'), findsNothing);

  // F2 renames the notebook that is open, and its tab follows.
  await rightClick(tester, inTree('Renamed').first);
  await tester.tap(inMenu('Open'));
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.f2, platform: 'windows');
  await tester.pumpAndSettle();
  expect(find.text('Rename notebook'), findsOneWidget);
  await tester.enterText(find.byKey(const ValueKey('rename-field')), 'Final');
  await tester.tap(find.byKey(const ValueKey('rename-confirm')));
  await tester.pumpAndSettle();
  expect(inTree('Final'), findsWidgets);
  final renamedTab = p.join(project.rootPath, 'notebooks', 'Final.ipynb');
  expect(find.byKey(ValueKey('tab-notebook:$renamedTab')), findsOneWidget);
  expect(find.byKey(ValueKey('tab-notebook:$notebookPath')), findsNothing);
  notebookPath = renamedTab;

  // Duplicate it, then delete the copy.
  await rightClick(tester, inTree('Final').first);
  await tester.tap(find.text('Duplicate'));
  await tester.pumpAndSettle();
  expect(
    File(p.join(project.rootPath, 'notebooks', 'Final copy.ipynb'))
        .existsSync(),
    isTrue,
  );
  expect(File(notebookPath).existsSync(), isTrue);
  await rightClick(tester, inTree('Final copy').first);
  await tester.tap(find.text('Delete…'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('confirm-action')));
  await tester.pumpAndSettle();
  expect(
    File(p.join(project.rootPath, 'notebooks', 'Final copy.ipynb'))
        .existsSync(),
    isFalse,
  );

  // A group header of the pane offers to add one.
  await rightClick(tester, inTree('NOTEBOOKS').first);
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
  await tester.tap(inMenu('Rename project…'));
  await tester.pumpAndSettle();
  expect(find.text('Rename project'), findsOneWidget);
  expect(find.textContaining('folder on disk keeps'), findsOneWidget);
  await tester.enterText(
    find.byKey(const ValueKey('rename-field')),
    'Pet studies',
  );
  await tester.tap(find.byKey(const ValueKey('rename-confirm')));
  await tester.pumpAndSettle();
  expect(projects.project(project.id)!.name, 'Pet studies');
  expect(projects.project(project.id)!.rootPath, project.rootPath);
  expect(inTree('Pet studies'), findsWidgets);
  expect(find.text('Demo'), findsNothing);

  // The pencil beside the name on the overview does the same.
  await tester.tap(find.text('Overview').first);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rename-project')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('rename-field')), 'Pets');
  await tester.tap(find.byKey(const ValueKey('rename-confirm')));
  await tester.pumpAndSettle();
  expect(projects.project(project.id)!.name, 'Pets');
}
