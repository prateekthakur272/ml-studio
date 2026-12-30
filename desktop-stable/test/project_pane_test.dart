import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/components/context_menu.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/model_list.dart'
    show formatBytes;
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/packages/env_activity.dart';
import 'package:ml_studio_desktop/features/packages/packages_controller.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/projects/explorer_target.dart';
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  final project = Project(
    id: 'p1',
    name: 'Pets',
    rootPath: '/work/pets',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    schemaVersion: 1,
  );

  Artifact artifact(
    String file, {
    bool weights = false,
    bool missing = false,
    int size = 12 * 1024 * 1024,
  }) => Artifact(
    id: 'artifacts/${weights ? 'weights' : 'models'}/$file',
    projectId: 'p1',
    displayName: file,
    uri: 'file:///work/pets/artifacts/models/$file',
    format: file.endsWith('.onnx') ? 'onnx' : 'pytorch',
    artifactKind: weights ? 'weights_only' : 'complete',
    sizeBytes: size,
    createdAt: DateTime.utc(2026),
    availabilityStatus: missing ? 'missing' : 'available',
  );

  ModelRecord record(
    Artifact a, {
    int nodes = 233,
    List<String> warnings = const [],
  }) => ModelRecord(
    id: a.id,
    projectId: 'p1',
    artifactId: a.id,
    name: a.displayName,
    supportLevel: 'full',
    warnings: warnings,
    nodeCount: nodes,
    createdAt: DateTime.utc(2026),
  );

  Dataset dataset(String name, {int samples = 216, int classes = 4}) => Dataset(
    id: '/data/$name',
    projectId: 'p1',
    name: name,
    path: '/data/$name',
    format: 'folders',
    task: 'classification',
    sampleCount: samples,
    classCount: classes,
    fingerprint: 'f',
    createdAt: DateTime.utc(2026),
  );

  Future<void> pump(
    WidgetTester tester, {
    List<(Artifact, ModelRecord)> models = const [],
    List<Dataset> datasets = const [],
    List<EvaluationRun> runs = const [],
    Map<String, double> progress = const {},
    VoidCallback? onEnvironment,
    String activeTab = '',
    EnvActivity? activity,
    List<WorkflowDef> workflowList = const [],
    List<Preset> presetList = const [],
    ValueChanged<String>? onOpenWorkflow,
    ValueChanged<Preset>? onOpenPreset,
    ValueChanged<Artifact>? onOpenModel,
    VoidCallback? onNewWorkflow,
    VoidCallback? onNewPreset,
    VoidCallback? onAddDataset,
    VoidCallback? onImportModel,
    VoidCallback? onNewTraining,
    VoidCallback? onNewEvaluation,
    List<String> collapsed = const [],
    ValueChanged<List<String>>? onCollapsed,
    List<MenuAction?> Function(ExplorerTarget)? menuFor,
  }) async {
    tester.view.physicalSize = const Size(600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = Preferences.inMemory();
    final services = AppServices(
      preferences: preferences,
      updates: UpdateController(
        checker: UpdateChecker(),
        preferences: preferences,
        currentVersion: () => '1.0.0',
      ),
      envActivity: activity ?? EnvActivity(const Stream.empty()),
    );
    final log = quietLog();
    final artifacts = MemoryArtifacts()..items.addAll(models);
    final modelsController = ModelsController(
      artifacts,
      WorkerManager(null),
      log,
    );
    await modelsController.load('p1');
    final datasetsController = DatasetsController(
      _Datasets(datasets),
      _DatasetBackend(),
      log,
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    await datasetsController.load('p1');
    final evaluations = EvaluationsController(
      _Runs(runs),
      _EvaluationBackend(),
      datasetsController,
      modelsController,
      log,
      readFile: (_) async => jsonEncode({'metrics': {}}),
    );
    // A run that was going when the app was last open has no process any more; these have one.
    evaluations.progress.addAll(progress);
    await evaluations.load('p1');
    final workflows = WorkflowsController(_Workflows(workflowList));
    await workflows.load('p1');
    final presets = PresetsController(_Presets(presetList));
    await presets.load('p1');
    addTearDown(() {
      workflows.dispose();
      presets.dispose();
    });
    await tester.pumpWidget(
      AppServicesScope(
        services: services,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: ProjectPane(
                project: project,
                models: modelsController,
                datasets: datasetsController,
                evaluations: evaluations,
                workflows: workflows,
                presets: presets,
                activeTab: activeTab,
                overviewTabId: 'overview',
                onOpenOverview: () {},
                onOpenModel: onOpenModel ?? (_) {},
                onImportModel: onImportModel,
                onAddDataset: onAddDataset,
                onNewTraining: onNewTraining,
                onNewEvaluation: onNewEvaluation,
                onOpenEnvironment: onEnvironment,
                onOpenWorkflow: onOpenWorkflow,
                onNewWorkflow: onNewWorkflow,
                onOpenPreset: onOpenPreset,
                onNewPreset: onNewPreset,
                onOpenNotebook: (_) {},
                initialCollapsed: collapsed,
                onCollapsedChanged: onCollapsed,
                menuFor: menuFor,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  EvaluationRun run(
    String id, {
    String status = 'completed',
    DateTime? at,
    String model = 'yolov8n.onnx',
    String data = 'pets',
  }) => EvaluationRun(
    id: id,
    projectId: 'p1',
    modelName: model,
    datasetId: '/data/$data',
    datasetName: data,
    task: 'classification',
    split: 'val',
    status: status,
    resultPath: '/r.json',
    metricsJson: status == 'completed' ? jsonEncode({'accuracy': 0.912}) : null,
    createdAt: at ?? DateTime.now().toUtc(),
  );

  testWidgets('the groups are named for what they hold, never as folders', (
    tester,
  ) async {
    final net = artifact('yolov8n.onnx');
    final w = artifact('best.pt', weights: true);
    await pump(
      tester,
      models: [(net, record(net)), (w, record(w))],
      datasets: [dataset('pets')],
      workflowList: [WorkflowDef(name: 'nightly')],
    );
    for (final group in [
      'DATA',
      'MODELS',
      'EXPERIMENTS',
      'AUTOMATIONS',
      'NOTEBOOKS',
    ]) {
      expect(find.text(group), findsOneWidget, reason: group);
    }
    for (final folder in [
      'artifacts/',
      'models/',
      'weights/',
      'datasets/',
      'workflows/',
      'presets/',
      'runs/',
      'training/',
      'evaluations/',
      'notebooks/',
      'Pets/',
      'projectspec.json',
    ]) {
      expect(find.text(folder), findsNothing, reason: folder);
    }
    // A model is named without its file extension.
    expect(find.text('yolov8n'), findsOneWidget);
    expect(find.text('yolov8n.onnx'), findsNothing);
    expect(find.text('best'), findsOneWidget);
  });

  testWidgets('a row says what the thing is, in a line under its name', (
    tester,
  ) async {
    final net = artifact('yolov8n.onnx');
    final w = artifact('best.pt', weights: true);
    final gone = artifact('old.onnx', missing: true);
    final warned = artifact('mobilenet.onnx');
    await pump(
      tester,
      models: [
        (net, record(net)),
        (w, record(w)),
        (gone, record(gone)),
        (warned, record(warned, warnings: ['An operator is unknown.'])),
      ],
      datasets: [dataset('pets'), dataset('one', samples: 1, classes: 1)],
    );
    expect(
      find.text('ONNX · ${formatBytes(net.sizeBytes)} · 233 nodes'),
      findsWidgets,
    );
    expect(find.textContaining('weights, not runnable yet'), findsOneWidget);
    expect(find.text('File missing'), findsOneWidget);
    expect(find.text('216 samples · 4 classes'), findsOneWidget);
    expect(find.text('1 sample · 1 class'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('data and models are in name order, experiments newest first', (
    tester,
  ) async {
    final b = artifact('b.onnx');
    final a = artifact('a.onnx');
    final now = DateTime.now().toUtc();
    await pump(
      tester,
      models: [(b, record(b)), (a, record(a))],
      datasets: [dataset('zebra'), dataset('Apple')],
      runs: [
        run(
          'old',
          at: now.subtract(const Duration(days: 3)),
          model: 'old.onnx',
        ),
        run(
          'new',
          at: now.subtract(const Duration(minutes: 5)),
          model: 'new.onnx',
        ),
      ],
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Apple'), lessThan(top('zebra')));
    expect(top('a'), lessThan(top('b')));
    expect(top('new on pets'), lessThan(top('old on pets')));
    expect(find.text('Evaluation · 5 min ago'), findsOneWidget);
    expect(find.text('Evaluation · 3 days ago'), findsOneWidget);
    expect(find.text('91.2%'), findsNWidgets(2));
  });

  testWidgets('what is running is lifted into a strip at the top', (
    tester,
  ) async {
    await pump(
      tester,
      runs: [
        run('r1', status: 'running', model: 'net.onnx'),
        run('r2'),
      ],
      progress: {'r1': 0.42},
    );
    expect(find.byKey(const ValueKey('pane-now')), findsOneWidget);
    expect(find.text('Evaluating net.onnx'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    // It is the first thing under Overview, above every group.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('pane-now'))).dy,
      lessThan(tester.getTopLeft(find.text('DATA')).dy),
    );
  });

  testWidgets('with nothing running there is no strip', (tester) async {
    await pump(tester, runs: [run('r2')]);
    expect(find.byKey(const ValueKey('pane-now')), findsNothing);
  });

  testWidgets('the Python environment is one row that opens the Environment', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onEnvironment: () => opened++);
    expect(find.text('Environment'), findsOneWidget);
    await tester.tap(find.text('Environment'));
    expect(opened, 1);
  });

  testWidgets(
    'the row is lit while its tab is open and spins while the host works',
    (tester) async {
      final events = StreamController<({String name, Object? payload})>();
      addTearDown(events.close);
      final activity = EnvActivity(events.stream);
      await pump(
        tester,
        onEnvironment: () {},
        activeTab: '$packagesTabPrefix${project.id}',
        activity: activity,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      events.add((
        name: 'env://progress',
        payload: {'projectId': 'p1', 'line': 'Installing torch…'},
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      events.add((name: 'env://finished', payload: {'projectId': 'p1'}));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets('without a packages screen there is no Environment row', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Environment'), findsNothing);
  });

  testWidgets('a group folds, and says so; a folded group stays folded', (
    tester,
  ) async {
    final net = artifact('yolov8n.onnx');
    final saved = <List<String>>[];
    await pump(tester, models: [(net, record(net))], onCollapsed: saved.add);
    expect(find.text('yolov8n'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-models')));
    await tester.pump();
    expect(find.text('yolov8n'), findsNothing);
    expect(saved.last, ['models']);
    await tester.tap(find.byKey(const ValueKey('group-models')));
    await tester.pump();
    expect(find.text('yolov8n'), findsOneWidget);
    expect(saved.last, isEmpty);
    // Opened again with the group folded, as the project was left.
    await tester.pumpWidget(const SizedBox());
    await pump(tester, models: [(net, record(net))], collapsed: ['models']);
    expect(find.text('yolov8n'), findsNothing);
    expect(find.text('MODELS'), findsOneWidget);
  });

  testWidgets('a group offers to add its first thing', (tester) async {
    var imported = 0;
    var added = 0;
    await pump(
      tester,
      onImportModel: () => imported++,
      onAddDataset: () => added++,
    );
    await tester.tap(find.text('Import a model'));
    await tester.tap(find.text('Add a dataset'));
    expect((imported, added), (1, 1));
  });

  testWidgets(
    'a plus makes what the group holds, or asks which when there are two',
    (tester) async {
      var dataset = 0;
      var workflow = 0;
      var preset = 0;
      await pump(
        tester,
        onAddDataset: () => dataset++,
        onNewWorkflow: () => workflow++,
        onNewPreset: () => preset++,
      );
      await tester.tap(find.byKey(const ValueKey('add-data')));
      expect(dataset, 1);
      await tester.tap(find.byKey(const ValueKey('add-automations')));
      await tester.pumpAndSettle();
      expect(find.text('New workflow…'), findsOneWidget);
      expect(find.text('New preset…'), findsOneWidget);
      await tester.tap(find.text('New preset…'));
      await tester.pumpAndSettle();
      expect((workflow, preset), (0, 1));
    },
  );

  testWidgets('a workflow and a preset are rows that open their editor', (
    tester,
  ) async {
    final backend = _Workflows([
      WorkflowDef(
        name: 'clean',
        steps: [WorkflowStep(id: 'train', kind: 'train')],
      ),
      WorkflowDef(
        name: 'full',
        steps: [
          WorkflowStep(id: 'train', kind: 'train'),
          WorkflowStep(id: 'score', kind: 'evaluate'),
        ],
      ),
    ]);
    expect(backend.listing, hasLength(2));
    final openedWorkflows = <String>[];
    final openedPresets = <String>[];
    await pump(
      tester,
      workflowList: backend.listing,
      presetList: [
        Preset(kind: 'train', name: 'fast'),
        Preset(kind: 'evaluate', name: 'strict'),
      ],
      onOpenWorkflow: openedWorkflows.add,
      onOpenPreset: (p) => openedPresets.add(p.tab),
    );
    expect(find.text('Workflow · 1 step'), findsOneWidget);
    expect(find.text('Workflow · 2 steps'), findsOneWidget);
    expect(find.text('Preset · evaluate'), findsOneWidget);
    await tester.tap(find.text('full'));
    await tester.tap(find.text('strict'));
    expect(openedWorkflows, ['full']);
    expect(openedPresets, ['preset:evaluate/strict']);
  });

  testWidgets('the filter keeps matching rows and drops empty groups', (
    tester,
  ) async {
    final net = artifact('yolov8n.onnx');
    final other = artifact('resnet.onnx');
    await pump(
      tester,
      models: [(net, record(net)), (other, record(other))],
      datasets: [dataset('pets')],
    );
    await tester.enterText(find.byType(TextField), 'yolo');
    await tester.pump();
    expect(find.text('yolov8n'), findsOneWidget);
    expect(find.text('resnet'), findsNothing);
    expect(find.text('pets'), findsNothing);
    expect(find.text('DATA'), findsNothing, reason: 'nothing in it matches');
    expect(find.text('MODELS'), findsOneWidget);
  });

  testWidgets(
    'clicking a model opens it, and a missing model cannot be opened',
    (tester) async {
      final net = artifact('yolov8n.onnx');
      final gone = artifact('old.onnx', missing: true);
      final opened = <String>[];
      await pump(
        tester,
        models: [(net, record(net)), (gone, record(gone))],
        onOpenModel: (a) => opened.add(a.id),
      );
      await tester.tap(find.text('yolov8n'));
      await tester.tap(find.text('old'));
      expect(opened, ['artifacts/models/yolov8n.onnx']);
    },
  );

  testWidgets('right-clicking a row asks the owner what it offers', (
    tester,
  ) async {
    final net = artifact('yolov8n.onnx');
    final asked = <ExplorerTarget>[];
    await pump(
      tester,
      models: [(net, record(net))],
      menuFor: (target) {
        asked.add(target);
        return [MenuAction('Open', Icons.open_in_new_rounded, () {})];
      },
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('yolov8n')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(asked.single, isA<ModelTarget>());
    expect(find.text('Open'), findsOneWidget);
  });
}

class _Datasets implements DatasetRepository {
  _Datasets(this.items);
  final List<Dataset> items;
  @override
  Future<void> save(Dataset dataset) async => items.add(dataset);
  @override
  Future<List<Dataset>> list(String projectId) async => [...items];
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
  }) async => throw UnimplementedError();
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

class _Runs implements EvaluationRepository {
  _Runs(this.items);
  final List<EvaluationRun> items;
  @override
  Future<void> save(EvaluationRun run) async => items.add(run);
  @override
  Future<List<EvaluationRun>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String runId) async {}
}

class _EvaluationBackend implements EvaluationBackend {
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

class _Presets implements PresetsBackend {
  _Presets(this.items);
  final List<Preset> items;
  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async => (presets: items, problems: const <String>[]);
  @override
  Future<void> save(String projectId, Preset preset) async {}
  @override
  Future<void> delete(String projectId, String kind, String name) async {}
}

class _Workflows implements WorkflowsBackend {
  _Workflows(this.listing);
  final List<WorkflowDef> listing;
  @override
  Future<WorkflowListing> list(String projectId) async =>
      WorkflowListing(listing, const []);
  @override
  Future<void> save(String projectId, WorkflowDef workflow) async {}
  @override
  Future<void> delete(String projectId, String name) async {}
  @override
  Future<WorkflowRunInfo> start(String projectId, String name) =>
      throw UnimplementedError();
  @override
  Future<void> cancel(String workflowRunId) async {}
  @override
  Future<List<WorkflowRunInfo>> runs(String projectId) async => const [];
  @override
  Stream<String> changes() => const Stream.empty();
}
