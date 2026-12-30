import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/packages/env_activity.dart';
import 'package:ml_studio_desktop/features/packages/packages_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_explorer.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  late Directory root;
  late Project project;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mls-explorer');
    project = Project(
      id: 'p1',
      name: 'Pets',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pump(
    WidgetTester tester, {
    VoidCallback? onEnvironment,
    String activeTab = '',
    EnvActivity? activity,
    PresetsController? presets,
    ValueChanged<Preset>? onOpenPreset,
    VoidCallback? onNewPreset,
    WorkflowsController? workflows,
    ValueChanged<String>? onOpenWorkflow,
    VoidCallback? onNewWorkflow,
    ValueChanged<String>? onOpenFile,
  }) async {
    tester.view.physicalSize = const Size(600, 900);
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
      envActivity: activity,
    );
    final log = quietLog();
    await tester.pumpWidget(
      AppServicesScope(
        services: services,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: ProjectExplorer(
                project: project,
                models: ModelsController(
                  MemoryArtifacts(),
                  WorkerManager(null),
                  log,
                ),
                activeTab: activeTab,
                overviewTabId: 'overview',
                onOpenOverview: () {},
                onOpenModel: (_) {},
                onOpenFile: onOpenFile ?? (_) {},
                onImportModel: null,
                onOpenEnvironment: onEnvironment,
                workflows: workflows,
                presets: presets,
                onOpenPreset: onOpenPreset,
                onNewPreset: onNewPreset,
                onOpenWorkflow: onOpenWorkflow,
                onNewWorkflow: onNewWorkflow,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the Python environment is one tile that opens the Environment tab',
    (tester) async {
      // Everything that makes up the environment is on disk, and none of it is a row.
      for (final name in [
        'projectspec.json',
        'pyproject.toml',
        'uv.lock',
        'uv.toml',
      ]) {
        File('${root.path}/$name').writeAsStringSync('x');
      }
      Directory('${root.path}/.venv/lib').createSync(recursive: true);
      var opened = 0;
      await pump(tester, onEnvironment: () => opened++);
      expect(find.text('Environment'), findsOneWidget);
      for (final hidden in [
        'projectspec.json',
        'pyproject.toml',
        'uv.lock',
        'uv.toml',
        '.venv/',
        'lib/',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      await tester.tap(find.text('Environment'));
      expect(opened, 1);
    },
  );

  testWidgets(
    'the tile is lit while its tab is open and spins while the host works on it',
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

  testWidgets('without a packages screen there is no tile', (tester) async {
    await pump(tester);
    expect(find.text('Environment'), findsNothing);
  });

  testWidgets(
    'weights and models sit in their own folders under artifacts, workflows keep their presets',
    (tester) async {
      Directory('${root.path}/workflows/presets/train')
          .createSync(recursive: true);
      File('${root.path}/workflows/clean.json').writeAsStringSync('{}');
      File('${root.path}/workflows/presets/train/fast.json')
          .writeAsStringSync('{}');
      await pump(tester);
      expect(find.text('artifacts/'), findsOneWidget);
      expect(find.text('models/'), findsOneWidget);
      expect(find.text('weights/'), findsOneWidget);
      expect(find.text('workflows/'), findsOneWidget);
      expect(find.text('clean'), findsOneWidget);
      expect(find.text('presets/'), findsOneWidget);
      expect(find.text('train · fast'), findsOneWidget);
      // A workflow is a tile named for it, not its file; the folder the person did not make is not a raw listing.
      expect(find.text('clean.json'), findsNothing);
    },
  );

  testWidgets(
    'a workflow is a tile that opens its panel, and the folder offers a new one',
    (tester) async {
      final backend = _Workflows()
        ..listing = [
          WorkflowDef(
            name: 'clean',
            steps: [WorkflowStep(id: 'train', kind: 'train')],
          ),
          WorkflowDef(
            name: 'full',
            steps: [WorkflowStep(id: 'train', kind: 'train')],
          ),
        ];
      final controller = WorkflowsController(backend);
      addTearDown(controller.dispose);
      await controller.load('p1');
      final opened = <String>[];
      var made = 0;
      await pump(
        tester,
        workflows: controller,
        onOpenWorkflow: opened.add,
        onNewWorkflow: () => made++,
      );
      expect(find.text('clean'), findsOneWidget);
      expect(find.text('full'), findsOneWidget);
      await tester.tap(find.text('full'));
      expect(opened, ['full']);
      await tester.tap(find.byTooltip('New workflow'));
      expect(made, 1);
    },
  );

  testWidgets('with no workflow panel a workflow opens as its file', (
    tester,
  ) async {
    Directory('${root.path}/workflows').createSync();
    File('${root.path}/workflows/clean.json').writeAsStringSync('{}');
    final files = <String>[];
    await pump(tester, onOpenFile: files.add);
    await tester.tap(find.text('clean'));
    expect(files.single, endsWith('workflows/clean.json'));
  });

  testWidgets('a workflow that could not be read is not a tile', (
    tester,
  ) async {
    Directory('${root.path}/workflows').createSync();
    File('${root.path}/workflows/broken.json').writeAsStringSync('{');
    final controller = WorkflowsController(_Workflows());
    addTearDown(controller.dispose);
    await controller.load('p1');
    await pump(tester, workflows: controller, onOpenWorkflow: (_) {});
    expect(find.text('broken'), findsNothing);
    expect(
      find.text('No workflows — New…'),
      findsNothing,
      reason: 'nothing to make it from here',
    );
  });
  testWidgets(
    'a preset is a tile that opens its panel, and presets/ offers a new one',
    (tester) async {
      final backend = _Presets()
        ..items = [
          Preset(kind: 'train', name: 'fast'),
          Preset(kind: 'evaluate', name: 'strict'),
        ];
      final presets = PresetsController(backend);
      addTearDown(presets.dispose);
      await presets.load('p1');
      final opened = <String>[];
      var made = 0;
      await pump(
        tester,
        presets: presets,
        onOpenPreset: (p) => opened.add(p.tab),
        onNewPreset: () => made++,
      );
      expect(find.text('presets/'), findsOneWidget);
      expect(find.text('train · fast'), findsOneWidget);
      expect(find.text('evaluate · strict'), findsOneWidget);
      await tester.tap(find.text('evaluate · strict'));
      expect(opened, ['preset:evaluate/strict']);
      await tester.tap(find.byTooltip('New preset'));
      expect(made, 1);
    },
  );

  testWidgets('with no preset panel a preset opens as its file', (
    tester,
  ) async {
    Directory('${root.path}/workflows/presets/train')
        .createSync(recursive: true);
    File('${root.path}/workflows/presets/train/fast.json')
        .writeAsStringSync('{}');
    final files = <String>[];
    await pump(tester, onOpenFile: files.add);
    await tester.tap(find.text('train · fast'));
    expect(files.single, endsWith('workflows/presets/train/fast.json'));
  });
}

class _Presets implements PresetsBackend {
  List<Preset> items = [];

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
  List<WorkflowDef> listing = [];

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
