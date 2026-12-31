// Renders the whole app with sample data, screen by screen, to look at.
//
//   flutter test integration_test/app_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluation_backend.dart';
import 'package:ml_studio_desktop/features/evaluations/evaluations_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_pane.dart';
import 'package:ml_studio_desktop/features/training/training_backend.dart';
import 'package:ml_studio_desktop/features/training/training_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/model_fixture.dart';
import '../test/support.dart';
import '../test/tensor_fakes.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A project with nothing in it yet.
const _empty = bool.fromEnvironment('EMPTY');
const _tall = bool.fromEnvironment('TALL');
const _small = bool.fromEnvironment('SMALL');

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

/// Eight epochs of a run that learns, then flattens.
String _epochs() => [
  for (var e = 1; e <= 8; e++)
    jsonEncode({
      'event': 'metrics',
      'epoch': e,
      'epochs': 8,
      'train_loss': 1.6 / (1 + 0.6 * e),
      'train_acc': 0.45 + 0.5 * (1 - 1 / (1 + 0.5 * e)),
      'val_loss': 1.5 / (1 + 0.5 * e) + (e > 5 ? 0.03 * (e - 5) : 0),
      'val_acc': 0.4 + 0.5 * (1 - 1 / (1 + 0.45 * e)),
      'lr': 0.001,
      'seconds': 41.5,
    }),
].join('\n');

class _Runs implements EvaluationRepository {
  _Runs(this.items);
  final List<EvaluationRun> items;
  @override
  Future<void> save(EvaluationRun run) async {}
  @override
  Future<List<EvaluationRun>> list(String projectId) async => items;
  @override
  Future<void> remove(String projectId, String runId) async {}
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
    'format': 'yolo',
    'task': 'detection',
    'fingerprint': 'f',
    'classes': [
      for (final (i, n, c) in [
        (0, 'person', 1520),
        (1, 'car', 910),
        (2, 'dog', 340),
        (3, 'bicycle', 120),
      ])
        {
          'index': i,
          'name': n,
          'count': c,
          'splits': {'train': c - 100, 'val': 100},
        },
    ],
    'sample_count': 800,
    'box_count': 2890,
    'unlabelled_count': 14,
    'splits': {'train': 700, 'val': 100},
    'boxes_per_image': {
      'min': 0,
      'max': 12,
      'counts': [14, 90, 210, 180, 120, 80, 50, 30, 14, 8, 3, 1],
    },
    'box_area': {
      'min': 0.001,
      'max': 0.6,
      'counts': [300, 700, 800, 520, 300, 150, 70, 30, 10, 6, 3, 1],
    },
    'problems': [
      {
        'kind': 'missing image',
        'sample': null,
        'detail': 'images/train/0412.jpg',
      },
    ],
    'problem_count': 1,
    'notes': [],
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

Map<String, Object?> _result() => {
  'task': 'detection',
  'split': 'val',
  'evaluated': 100,
  'skipped': 0,
  'duration_s': 41.3,
  'notes': <String>[],
  'metrics': {
    'map': 0.372,
    'map50': 0.528,
    'map75': 0.401,
    'precision': 0.61,
    'recall': 0.55,
    'f1': 0.58,
    'best_confidence': 0.31,
  },
  'classes': [
    {
      'name': 'person',
      'support': 1520,
      'precision': 0.7,
      'recall': 0.66,
      'f1': 0.68,
      'ap': 0.45,
      'ap50': 0.62,
    },
    {
      'name': 'car',
      'support': 910,
      'precision': 0.6,
      'recall': 0.5,
      'f1': 0.55,
      'ap': 0.38,
      'ap50': 0.55,
    },
    {
      'name': 'dog',
      'support': 340,
      'precision': 0.5,
      'recall': 0.41,
      'f1': 0.45,
      'ap': 0.3,
      'ap50': 0.44,
    },
  ],
  'confusion': {
    'labels': ['person', 'car', 'dog', '(nothing)'],
    'matrix': [
      [1003, 12, 4, 501],
      [9, 455, 2, 444],
      [3, 1, 140, 196],
      [210, 120, 40, 0],
    ],
  },
  'pr_curves': [
    {
      'name': 'person',
      'points': [
        [0.0, 1.0],
        [0.3, 0.9],
        [0.6, 0.7],
        [0.8, 0.4],
        [0.9, 0.1],
      ],
    },
    {
      'name': 'car',
      'points': [
        [0.0, 1.0],
        [0.3, 0.85],
        [0.5, 0.6],
        [0.7, 0.3],
        [0.8, 0.05],
      ],
    },
  ],
  'by_confidence': [
    for (var i = 1; i < 20; i++) [i / 20, 0.4 + i / 40, 0.9 - i / 25, 0.55],
  ],
  'samples': [],
};

Future<Uint8List> _graphBytes() async => sampleBytes();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the app, screen by screen', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=...');
    tester.view.physicalSize = _small
        ? const Size(800, 500)
        : Size(1470, _tall ? 1500 : 900);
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
          uri: 'file:///models/$name',
          format: format,
          artifactKind: format == 'onnx' ? 'complete' : 'weights_only',
          sizeBytes: size,
          createdAt: now,
          availabilityStatus: 'available',
        );
    ModelRecord model(
      String id,
      Artifact a,
      int nodes, {
      List<String> warnings = const [],
    }) => ModelRecord(
      id: 'm$id',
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
    final llama = artifact('a3', 'tinyllama-1.1b-q4.gguf', 'gguf', 669000000);
    final repository = MemoryArtifacts()
      ..items.addAll(
        _empty
            ? []
            : [
                (yolo, model('1', yolo, 233)),
                (
                  mobile,
                  model(
                    '2',
                    mobile,
                    73,
                    warnings: ['Unsupported operator: QLinearConv'],
                  ),
                ),
                (llama, model('3', llama, 0)),
              ],
      );
    final backend = FakeModelBackend(graph: await _graphBytes())
      ..inspection = inspectionOf('onnx', 'complete', nodes: 233);
    final models = ModelsController(repository, worker, log, backend: backend);
    final datasets = DatasetsController(
      _Datasets(
        _empty
            ? []
            : [
                Dataset(
                  id: 'd1',
                  projectId: 'p0',
                  name: 'street-scenes',
                  path: '/data/street',
                  format: 'yolo',
                  task: 'detection',
                  sampleCount: 800,
                  classCount: 4,
                  fingerprint: 'f',
                  createdAt: now,
                ),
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
              ],
      ),
      _DatasetBackend(),
      log,
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    final evaluations = EvaluationsController(
      _Runs(
        _empty
            ? []
            : [
                EvaluationRun(
                  id: 'r1',
                  projectId: 'p0',
                  modelName: 'yolov8n.onnx',
                  datasetId: 'd1',
                  datasetName: 'street-scenes',
                  task: 'detection',
                  split: 'val',
                  status: 'completed',
                  resultPath: '/p0/runs/r1.json',
                  metricsJson: jsonEncode(_result()['metrics']),
                  createdAt: now,
                ),
                EvaluationRun(
                  id: 'r2',
                  projectId: 'p0',
                  modelName: 'mobilenetv2-12-int8.onnx',
                  datasetId: 'd2',
                  datasetName: 'pets-classification',
                  task: 'classification',
                  split: 'val',
                  status: 'completed',
                  resultPath: '/p0/runs/r2.json',
                  metricsJson: jsonEncode({'accuracy': 0.874}),
                  createdAt: now,
                ),
              ],
      ),
      _EvalBackend(),
      datasets,
      models,
      log,
      readFile: (_) async => jsonEncode(_result()),
    );
    final training = TrainingController(
      _Trainings(
        _empty
            ? []
            : [
                TrainingRun(
                  id: 't1',
                  projectId: 'p0',
                  name: 'pets-resnet18',
                  architecture: 'resnet18',
                  datasetId: 'd2',
                  datasetName: 'pets-classification',
                  status: 'completed',
                  runDir: '/p0/runs/train-t1',
                  configJson: jsonEncode({
                    'name': 'pets-resnet18',
                    'architecture': 'resnet18',
                    'epochs': 8,
                    'batch_size': 32,
                    'lr': 0.001,
                    'optimizer': 'adamw',
                    'image_size': 224,
                    'device': 'mps',
                    'flip': true,
                    'colour': false,
                  }),
                  epochs: 8,
                  bestEpoch: 8,
                  bestValAcc: 0.884,
                  modelName: 'pets-resnet18.onnx',
                  createdAt: now,
                ),
                TrainingRun(
                  id: 't2',
                  projectId: 'p0',
                  name: 'pets-mobilenet',
                  architecture: 'mobilenet_v3_small',
                  datasetId: 'd2',
                  datasetName: 'pets-classification',
                  status: 'cancelled',
                  runDir: '/p0/runs/train-t2',
                  configJson: '{}',
                  epochs: 20,
                  createdAt: now,
                ),
              ],
      ),
      _TrainBackend(),
      datasets,
      models,
      evaluations,
      log,
      readFile: (path) async => path.contains('train-t1') ? _epochs() : '',
    );
    final services = FakeServices().services;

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
      await tester.pump(const Duration(milliseconds: 600));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> tapText(String text) async {
      await tester.tap(find.text(text).first);
      await tester.pump(const Duration(milliseconds: 700));
    }

    await tester.pump(const Duration(seconds: 1));
    await shot('1-start');

    await projects.create('Vision', '/work');
    await tester.pump(const Duration(seconds: 2));
    await shot('2-overview');
    if (_empty || _tall || _small) return;

    await tapText('yolov8n.onnx');
    await tester.pump(const Duration(seconds: 1));
    await shot('3-model');

    // Everything is reachable from the explorer, without going back to Overview.
    await tapText('street-scenes');
    await tester.pump(const Duration(seconds: 1));
    await shot('4-dataset');
    await tapText('Statistics');
    await shot('5-dataset-stats');

    await tapText('yolov8n.onnx on street-scenes');
    await tester.pump(const Duration(seconds: 1));
    await shot('6-evaluation');
    await tapText('Charts');
    await shot('7-evaluation-charts');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await shot('8-palette');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);

    // Right-click menus of the side pane.
    Future<void> menuShot(String row, String name) async {
      await tester.tap(
        find
            .descendant(of: find.byType(ProjectPane), matching: find.text(row))
            .first,
        buttons: kSecondaryButton,
      );
      await tester.pump(const Duration(milliseconds: 500));
      await shot(name);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await menuShot('yolov8n.onnx', '11-menu-model');
    await menuShot('street-scenes', '12-menu-dataset');
    await menuShot('pets-mobilenet', '13-menu-training');
    await menuShot('Vision', '14-menu-project');

    await tapText('pets-resnet18');
    await tester.pump(const Duration(seconds: 1));
    await shot('9-training');
    await tapText('Repeat with changes…');
    await tester.pump(const Duration(seconds: 1));
    await shot('10-train-dialog');
  });
}
