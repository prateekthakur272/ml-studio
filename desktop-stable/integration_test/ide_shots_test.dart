// Renders the new IDE-style screens of the app with sample data, to look at.
//
//   ML_STUDIO_BUNDLE=0 flutter test integration_test/ide_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/packages/env_activity.dart';
import 'package:ml_studio_desktop/features/packages/packages_backend.dart';
import 'package:ml_studio_desktop/features/packages/packages_controller.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/training/training_controller.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/fake_playground_backend.dart' show sampleSignature;
import '../test/model_fixture.dart';
import '../test/support.dart';
import '../test/tensor_fakes.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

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
    'sample_count': 3680,
    'splits': {'train': 3000, 'val': 680},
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

const _evaluationResult = <String, Object?>{
  'task': 'classification',
  'split': 'val',
  'evaluated': 368,
  'skipped': 0,
  'duration_s': 12.5,
  'notes': <String>[],
  'metrics': {'accuracy': 0.884, 'f1': 0.87, 'top5': 0.97},
  'classes': [
    {
      'name': 'cat',
      'support': 120,
      'precision': 0.92,
      'recall': 0.88,
      'f1': 0.9,
    },
    {
      'name': 'dog',
      'support': 140,
      'precision': 0.9,
      'recall': 0.91,
      'f1': 0.9,
    },
    {
      'name': 'bird',
      'support': 108,
      'precision': 0.8,
      'recall': 0.82,
      'f1': 0.81,
    },
  ],
  'confusion': {
    'labels': ['cat', 'dog', 'bird'],
    'matrix': [
      [106, 8, 6],
      [5, 127, 8],
      [10, 9, 89],
    ],
  },
  'pr_curves': [
    {
      'name': 'cat',
      'points': [
        [0.1, 1.0],
        [0.5, 0.95],
        [0.9, 0.7],
      ],
    },
  ],
  'confidence': {
    'correct': [2, 5, 20, 80, 200],
    'wrong': [10, 12, 8, 4, 1],
  },
  'calibration': [
    [0.5, 0.45, 40],
    [0.8, 0.78, 120],
    [0.95, 0.93, 200],
  ],
  'samples': [
    {
      'id': 1,
      'truth': 'cat',
      'predicted': 'dog',
      'confidence': 0.6,
      'correct': false,
    },
    {
      'id': 2,
      'truth': 'dog',
      'predicted': 'dog',
      'confidence': 0.97,
      'correct': true,
    },
  ],
};

class _Runs implements EvaluationRepository {
  _Runs([this.items = const []]);
  final List<EvaluationRun> items;
  @override
  Future<void> save(EvaluationRun run) async {}
  @override
  Future<List<EvaluationRun>> list(String projectId) async => items;
  @override
  Future<void> remove(String projectId, String runId) async {}
}

class _EvalBackend implements EvaluationBackend {
  @override
  bool get ready => true;
  @override
  Future<ModelSignature> describe(String modelPath) async => sampleSignature();
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) =>
      const Stream.empty();
  @override
  Future<void> cancel(String taskId) async {}
}

class _Trainings implements TrainingRepository {
  _Trainings(this.items);
  final List<TrainingRun> items;
  @override
  Future<void> save(TrainingRun run) async {}
  @override
  Future<List<TrainingRun>> list(String projectId) async => items;
  @override
  Future<void> remove(String projectId, String runId) async {}
}

class _TrainBackend implements TrainingBackend {
  @override
  bool get ready => true;
  @override
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration) =>
      const Stream.empty();
  @override
  Future<void> cancel(String taskId) async {}
  @override
  Future<String?> folderOf(String project, String appTask) async => null;
  @override
  Future<void> discard(String project, String appTask) async {}
}

class _Packages implements PackagesBackend {
  @override
  bool get ready => true;
  @override
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  ) => Stream.value(
    TaskUpdate(
      status: TaskStatus.completed,
      details: {
        'ready': true,
        'python': '/Users/you/Vision/.venv/bin/python',
        'python_version': '3.12.9',
        'packages': [
          {'name': 'ipykernel', 'version': '6.29.5', 'direct': true},
          {'name': 'torch', 'version': '2.5.1', 'direct': true},
          {'name': 'numpy', 'version': '2.1.3', 'direct': false},
        ],
      },
    ),
  );
  @override
  Future<void> cancel(String taskId) async {}
}

class _Workflows implements WorkflowsBackend {
  final defs = [
    WorkflowDef(
      name: 'nightly',
      steps: [
        WorkflowStep(
          id: 'fit',
          kind: 'train',
          config: {
            'dataset': 'pets-classification',
            'model': 'resnet18',
            'epochs': 10,
            'batch_size': 32,
            'image_size': 224,
            'lr': 0.001,
            'optimizer': 'adamw',
            'device': 'auto',
            'augment': {'flip': true, 'color': false},
          },
        ),
        WorkflowStep(
          id: 'score',
          kind: 'evaluate',
          needs: ['fit'],
          config: {
            'dataset': 'pets-classification',
            'model': {'from': 'fit'},
            'confidence': 0.25,
            'overlap': 0.45,
          },
        ),
      ],
    ),
  ];
  @override
  Future<WorkflowListing> list(String projectId) async =>
      WorkflowListing(defs, const []);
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
  Future<List<WorkflowRunInfo>> runs(String projectId) async => [
    WorkflowRunInfo(
      id: 'w3',
      workflowName: 'nightly',
      status: 'running',
      createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
      steps: const [
        WorkflowStepState(id: 'fit', status: 'running'),
        WorkflowStepState(id: 'score', status: 'pending'),
      ],
    ),
    WorkflowRunInfo(
      id: 'w2',
      workflowName: 'nightly',
      status: 'completed',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      steps: const [
        WorkflowStepState(
          id: 'fit',
          status: 'completed',
          output: '/work/Vision/artifacts/models/pets.onnx',
        ),
        WorkflowStepState(
          id: 'score',
          status: 'completed',
          output: '/work/Vision/runs/w2/score.json',
        ),
      ],
    ),
    WorkflowRunInfo(
      id: 'w1',
      workflowName: 'nightly',
      status: 'failed',
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      steps: const [
        WorkflowStepState(
          id: 'fit',
          status: 'failed',
          error: 'The dataset has fewer than two classes.',
        ),
        WorkflowStepState(id: 'score', status: 'skipped'),
      ],
    ),
  ];
  @override
  Stream<String> changes() => const Stream.empty();
}

class _Presets implements PresetsBackend {
  final items = [
    Preset(
      kind: 'train',
      name: 'quick try',
      description: 'Two epochs on the small CNN',
      config: {
        'dataset': 'pets-classification',
        'model': 'simple_cnn',
        'epochs': 2,
        'batch_size': 16,
        'image_size': 64,
        'lr': 0.01,
        'optimizer': 'adamw',
        'device': 'auto',
        'augment': {'flip': true, 'color': false},
      },
    ),
    Preset(
      kind: 'evaluate',
      name: 'strict',
      description: 'High confidence',
      config: {'confidence': 0.6, 'overlap': 0.45},
    ),
  ];
  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async => (presets: items, problems: const <String>[]);
  @override
  Future<void> save(String projectId, Preset preset) async {}
  @override
  Future<void> delete(String projectId, String kind, String name) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the new screens', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=...');
    tester.view.physicalSize = const Size(1470, 900);
    tester.view.devicePixelRatio = 1;
    final boundary = GlobalKey();
    final log = quietLog();
    final worker = WorkerManager(null);
    final projects = ProjectsController(MemoryProjects(), log);
    await projects.load();

    final now = DateTime.utc(2026, 12, 15);
    Artifact artifact(String id, String name, String format, int size) =>
        Artifact(
          id: id,
          projectId: 'p0',
          displayName: name,
          uri: 'file:///work/Vision/artifacts/models/$name',
          format: format,
          artifactKind: format == 'onnx' ? 'complete' : 'weights_only',
          sizeBytes: size,
          createdAt: now,
          availabilityStatus: 'available',
        );
    ModelRecord record(
      Artifact a,
      int nodes, {
      List<String> warnings = const [],
    }) => ModelRecord(
      id: 'm${a.id}',
      projectId: 'p0',
      artifactId: a.id,
      name: a.displayName,
      framework: 'PyTorch',
      frameworkVersion: '2.4',
      supportLevel: warnings.isEmpty ? 'full' : 'partial',
      warnings: warnings,
      nodeCount: nodes,
      createdAt: now,
    );
    final yolo = artifact('a1', 'yolov8n.onnx', 'onnx', 12850962);
    final mobile = artifact('a2', 'mobilenetv2-12-int8.onnx', 'onnx', 3655033);
    final weights = artifact('a3', 'best.pt', 'pytorch', 45000000);
    final repository = MemoryArtifacts()
      ..items.addAll([
        (yolo, record(yolo, 233)),
        (
          mobile,
          record(mobile, 73, warnings: ['Unsupported operator: QLinearConv']),
        ),
        (weights, record(weights, 0)),
      ]);
    final backend = FakeModelBackend(graph: sampleBytes())
      ..inspection = inspectionOf('onnx', 'complete', nodes: 233);
    final models = ModelsController(repository, worker, log, backend: backend);
    final datasets = DatasetsController(
      _Datasets([
        Dataset(
          id: 'd2',
          projectId: 'p0',
          name: 'pets-classification',
          path: '/data/pets',
          format: 'folders',
          task: 'classification',
          sampleCount: 3680,
          classCount: 37,
          fingerprint: 'g',
          createdAt: now,
        ),
      ]),
      _DatasetBackend(),
      log,
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    final resultFile = File('${Directory.systemTemp.path}/mls-eval-result.json')
      ..writeAsStringSync(jsonEncode(_evaluationResult));
    final evaluationRun = EvaluationRun(
      id: 'e1',
      projectId: 'p0',
      modelName: 'resnet18.onnx',
      datasetId: 'd2',
      datasetName: 'pets-classification',
      task: 'classification',
      split: 'val',
      status: 'completed',
      resultPath: resultFile.path,
      createdAt: now,
      metricsJson: jsonEncode({'accuracy': 0.884, 'f1': 0.87}),
    );
    final evaluations = EvaluationsController(
      _Runs([evaluationRun]),
      _EvalBackend(),
      datasets,
      models,
      log,
    );
    final training = TrainingController(
      _Trainings([
        TrainingRun(
          id: 't1',
          projectId: 'p0',
          name: 'pets-resnet18',
          architecture: 'resnet18',
          datasetId: 'd2',
          datasetName: 'pets-classification',
          status: 'completed',
          runDir: '/p0/runs/train-t1',
          configJson: '{}',
          epochs: 8,
          bestEpoch: 8,
          bestValAcc: 0.884,
          modelName: 'pets-resnet18.onnx',
          createdAt: now,
        ),
      ]),
      _TrainBackend(),
      datasets,
      models,
      evaluations,
      log,
      readFile: (_) async => '',
    );
    final packages = PackagesController(
      _Packages(),
      log,
      pythonFolder: '/tmp/mls-shots-python',
    );
    final workflows = WorkflowsController(_Workflows());
    final presets = PresetsController(_Presets());

    final envEvents =
        StreamController<({String name, Object? payload})>.broadcast();
    final preferences = Preferences.inMemory();
    final services = AppServices(
      preferences: preferences,
      updates: UpdateController(
        checker: UpdateChecker(),
        preferences: preferences,
        currentVersion: () => '1.0.0',
      ),
      envActivity: EnvActivity(envEvents.stream),
    );

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work',
          models: models,
          datasets: datasets,
          evaluations: evaluations,
          training: training,
          packages: packages,
          workflows: workflows,
          presets: presets,
          hostCall: (command, args) async => switch (command) {
            'dataset_mounts' => [
              {
                'name': 'pets-classification',
                'path': '/data/pets',
                'exists': true,
              },
              {'name': 'cars', 'path': '/data/cars-old', 'exists': false},
            ],
            'directory_mounts' => [
              {'name': 'samples', 'path': '/data/samples', 'exists': true},
            ],
            _ => null,
          },
          pickModelFile: () async => null,
          themeController: ThemeController(
            _dark ? ThemeMode.dark : ThemeMode.light,
          ),
          windowController: const DesktopWindowController(nativeChrome: false),
          services: services,
        ),
      ),
    );

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> tapKey(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> tapExplorer(String text) async {
      await tester.tap(
        find
            .descendant(of: find.byType(ProjectPane), matching: find.text(text))
            .first,
      );
      await tester.pump(const Duration(milliseconds: 700));
    }

    await tester.pump(const Duration(seconds: 1));
    await shot('00-launcher');
    await projects.create('Vision', '/work');
    await tester.pump(const Duration(seconds: 2));
    // The app keeps how a project was left; start every run on the project's own pane.
    await tapKey('navigator-project');

    // Something going on: Python being set up (the workflow run above is going on too).
    envEvents.add((
      name: 'env://progress',
      payload: {
        'projectId': 'p0',
        'line': 'Installing torch, torchvision, onnx…',
      },
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await shot('01-overview-with-activity');

    await tester.tap(find.byKey(const ValueKey('activity-viewer')));
    await tester.pump(const Duration(milliseconds: 500));
    await shot('02-activity-list');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    // The list closes on a click outside it.
    await tester.tapAt(const Offset(700, 700));
    await tester.pump(const Duration(milliseconds: 300));
    envEvents.add((name: 'env://finished', payload: {'projectId': 'p0'}));

    // The project editor, one tab at a time.
    await tapExplorer('Vision');
    await shot('03-project-general');
    for (final (key, name) in [
      ('python', '04-project-python'),
      ('data', '05-project-data'),
      ('sandbox', '06-project-sandbox'),
      ('artifacts', '07-project-artifacts'),
    ]) {
      await tapKey('project-section-$key');
      await shot(name);
    }

    // The navigators.
    await tapKey('navigator-runs');
    await shot('09-navigator-runs');
    await tapKey('navigator-issues');
    await shot('10-navigator-issues');
    await tapKey('navigator-project');

    // Workflow and preset panels.
    await tapExplorer('nightly');
    await shot('11-workflow');
    await tapExplorer('quick try');
    await shot('12-preset');

    // A model, with the jump bar, and the inspector's tabs.
    await tapExplorer('yolov8n');
    await tester.pump(const Duration(seconds: 1));
    await shot('13-model-details');
    await tapKey('inspector-help');
    await shot('14-inspector-help');
    await tapKey('inspector-details');
    await tapKey('jump-segment-1');
    await shot('16-jump-bar-menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));

    // The training dialog, with its preset line.
    await tapExplorer('pets-resnet18');
    await tester.pump(const Duration(seconds: 1));
    // The plus of the Experiments group offers a training or an evaluation.
    await tester.tap(find.byKey(const ValueKey('add-experiments')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('New training run…'));
    await tester.pump(const Duration(milliseconds: 600));
    await shot('17-training-dialog');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));

    // The rest of the panes.
    await tapExplorer('best');
    await tester.pump(const Duration(seconds: 1));
    await shot('18-weights-tensors');
    await tapExplorer('pets-classification');
    await tester.pump(const Duration(seconds: 1));
    await shot('19-dataset');
    await tapExplorer('Environment');
    await tester.pump(const Duration(seconds: 1));
    await shot('20-environment');
    await tester.tap(find.byTooltip('Open Settings'));
    await tester.pump(const Duration(milliseconds: 600));
    await shot('21-settings');
    await tester.tap(find.byTooltip('Toggle task panel'));
    await tester.pump(const Duration(milliseconds: 600));
    await shot('22-task-panel');
    await tapExplorer('pets-resnet18');
    await tester.pump(const Duration(seconds: 1));
    await shot('23-training-run');
    await tapExplorer('resnet18 on pets-classification');
    await tester.pump(const Duration(seconds: 2));
    await shot('24-evaluation-run');
    await tester.tap(find.text('Charts'));
    await tester.pump(const Duration(seconds: 1));
    await shot('25-evaluation-charts');
    await tester.tap(find.text('Samples'));
    await tester.pump(const Duration(seconds: 1));
    await shot('26-evaluation-samples');

    // The dialogs the status bar and the plus buttons open.
    await tapKey('about');
    await tester.pump(const Duration(milliseconds: 600));
    await shot('27-about-dialog');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    await tapKey('developer');
    await tester.pump(const Duration(milliseconds: 600));
    await shot('28-developer-dialog');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('add-experiments')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('New evaluation…'));
    await tester.pump(const Duration(milliseconds: 900));
    await shot('29-evaluation-dialog');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('add-automations')));
    await tester.pump(const Duration(milliseconds: 500));
    await shot('30-automations-menu');
  });
}
