import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/components/inspector.dart';
import 'package:ml_studio_desktop/components/layout.dart';
import 'package:ml_studio_desktop/components/modifiers.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  late ProjectsController projects;
  late WorkerManager worker;

  Future<void> pumpApp(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    worker = WorkerManager(null);
    projects = ProjectsController(MemoryProjects(), log);
    await projects.load();
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => '/work/demo',
        models: ModelsController(MemoryArtifacts(), worker, log),
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
      ),
    );
  }

  testWidgets('start screen creates project, opens IDE with side-pane config', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('Start'), findsWidgets);
    expect(find.text('Recent Projects'), findsOneWidget);
    expect(find.textContaining('No projects yet'), findsOneWidget);

    await tester.tap(find.text('New project').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      'Demo',
    );
    await tester.tap(find.text('Choose folder'));
    await tester.pumpAndSettle();
    expect(find.text('/work/demo/Demo'), findsWidgets);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(projects.projects.single.rootPath, '/work/demo/Demo');
    // Side pane shows clean navigation without raw project files; Overview panel holds config & properties.
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('0 models'), findsWidgets);
    expect(find.text('Run self-test'), findsNothing);
    expect(find.text('Import model'), findsWidgets);
    expect(find.text('artifacts/'), findsOneWidget);
    expect(find.text('Project'), findsWidgets);
    expect(find.text('models/'), findsOneWidget);
    expect(find.text('No models — Import…'), findsOneWidget);
    expect(find.text('PROJECT FILES'), findsNothing);
    // The settings are an editor of their own, opened from the Overview (or by clicking the project).
    expect(find.text('Default model format'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('project-settings')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('project-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Default model format'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('project-section-python')));
    await tester.pumpAndSettle();
    expect(find.text('Python version'), findsOneWidget);
    expect(find.text('Auto-saved'), findsNothing);
    expect(find.text('Save config'), findsNothing);
    expect(find.text('Revert'), findsNothing);
    expect(find.byTooltip('Toggle inspector pane'), findsOneWidget);
    expect(find.byTooltip('Toggle warnings pane'), findsOneWidget);
    expect(find.byTooltip('Toggle task panel'), findsOneWidget);
    expect(find.byTooltip('Recent Projects'), findsNothing);
    expect(find.byTooltip('New project'), findsNothing);
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.text('Recent Projects'), findsNothing);
    expect(find.text('Worker stopped'), findsNothing);
    // The status bar no longer carries a worker chip; status is in Settings.
    expect(find.widgetWithText(StatusChip, 'worker stopped'), findsNothing);
    // Two tabs: the Overview, and the project editor opened above.
    expect(find.byTooltip('Close tab'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Close tab').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close tab'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close tab'), findsNothing);

    await tester.tap(find.byTooltip('Toggle inspector pane'));
    await tester.pumpAndSettle();
    expect(find.text('IDENTITY'), findsNothing);
    await tester.tap(find.byTooltip('Toggle inspector pane'));
    await tester.pumpAndSettle();
    expect(find.text('IDENTITY'), findsOneWidget);
    expect(find.byType(InspectorTargetCard), findsNothing);

    await tester.tap(find.byTooltip('Switch to JSON view'));
    await tester.pumpAndSettle();
    expect(find.text('JSON'), findsOneWidget);
    await tester.tap(find.byTooltip('Switch to property grid'));
    await tester.pumpAndSettle();
    expect(find.text('IDENTITY'), findsOneWidget);

    // Warning icon in toolbar opens Android Studio-style Warnings pane; Inspector switches back.
    await tester.tap(find.byTooltip('Toggle warnings pane'));
    await tester.pumpAndSettle();
    expect(find.text('Warnings'), findsOneWidget);
    expect(find.text('Project'), findsWidgets);
    expect(find.text('Current'), findsOneWidget);
    expect(find.text('Runtime'), findsOneWidget);
    // Opening the project started the runtime, which cannot start without a host here: that is the one warning.
    expect(find.textContaining('host library'), findsWidgets);
    expect(find.text('IDENTITY'), findsNothing);
    await tester.tap(find.byTooltip('Close warnings pane'));
    await tester.pumpAndSettle();
    expect(find.text('Warnings'), findsNothing);
    await tester.tap(find.byTooltip('Toggle inspector pane'));
    await tester.pumpAndSettle();
    expect(find.text('IDENTITY'), findsOneWidget);
    expect(find.byType(InspectorTargetCard), findsNothing);

    // Task pane is closed by default, opens from toolbar, and closes via 'Close task pane'.
    expect(find.byTooltip('Close task pane'), findsNothing);
    await tester.tap(find.byTooltip('Toggle task panel'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close task pane'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Logs'), findsOneWidget);
    await tester.tap(find.text('Logs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close task pane'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close task pane'), findsNothing);

    expect(find.byTooltip('Close project & return to Start'), findsNothing);
    expect(find.byIcon(Icons.home_outlined), findsNothing);
    projects.closeActive();
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsWidgets);
    expect(find.text('Demo'), findsOneWidget);
  });

  testWidgets('shows validation errors in the dialog', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('New project').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a project name.'), findsOneWidget);
  });

  testWidgets('deleting asks for confirmation', (tester) async {
    await pumpApp(tester);
    await projects.create('Demo', '/work/demo');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('project-settings')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('project-settings')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('delete-project')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('delete-project')));
    await tester.pumpAndSettle();
    expect(projects.projects, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('confirm-delete-project')));
    await tester.pumpAndSettle();
    expect(projects.projects, isEmpty);
  });

  testWidgets('explains an unavailable worker and disables the self-test', (
    tester,
  ) async {
    await pumpApp(tester);
    await projects.create('Demo', '/work/demo');
    await worker.start();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Settings'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The ML Studio host library was not found'),
      findsOneWidget,
    );
    expect(find.widgetWithText(StatusChip, 'worker failed'), findsNothing);
    expect(
      find.descendant(
        of: find.byTooltip('Toggle warnings pane'),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Toggle warnings pane'));
    await tester.pumpAndSettle();
    expect(find.text('Runtime & Logs'), findsOneWidget);
    expect(find.text('Worker failed'), findsOneWidget);
    await tester.tap(find.byTooltip('Toggle task panel'));
    await tester.pumpAndSettle();
    final button = tester.widget<Btn>(
      find.widgetWithText(Btn, 'Run worker self-test'),
    );
    expect(button.onClick, isNull);
  });

  testWidgets('panels collapse and fit a small window', (tester) async {
    await pumpApp(tester, size: const Size(800, 500));
    await projects.create('Demo', '/work/demo');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Toggle warnings pane'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Toggle task panel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Hide Explorer'));
    await tester.pumpAndSettle();
    expect(find.text('models/'), findsNothing);
  });

  testWidgets(
    'the side pane shows the project\'s folders as tiles, not raw files',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('ml360_explorer_');
      addTearDown(() => temp.deleteSync(recursive: true));

      await pumpApp(tester);
      await projects.create('Demo', temp.path);
      final root = projects.projects.single.rootPath;
      // What a project holds: its own settings and Python environment (hidden), the app's folders, and the person's own.
      Directory(root).createSync(recursive: true);
      for (final name in [
        'projectspec.json',
        'pyproject.toml',
        'uv.lock',
        'uv.toml',
        '.gitignore',
      ]) {
        File('$root/$name').writeAsStringSync('x');
      }
      Directory('$root/.venv/bin').createSync(recursive: true);
      Directory('$root/artifacts/models').createSync(recursive: true);
      Directory('$root/notebooks').createSync(recursive: true);
      File('$root/notebooks/Study.ipynb').writeAsStringSync('{}');
      Directory('$root/data').createSync(recursive: true);
      File('$root/data/a.csv').writeAsStringSync('x\n');
      File('$root/data/b.csv').writeAsStringSync('x\n');
      await tester.pumpAndSettle();

      // The real folders, in the app's own words; the Python environment is one tile.
      expect(find.text('artifacts/'), findsOneWidget);
      expect(find.text('models/'), findsOneWidget);
      expect(find.text('weights/'), findsOneWidget);
      // Settings and environment files are not shown (a notebook is a tile named for what it is: see the context menu test).
      for (final hidden in [
        'projectspec.json',
        'pyproject.toml',
        'uv.lock',
        'uv.toml',
        '.venv',
        '.venv/',
        '.gitignore',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
      expect(find.text('Study.ipynb'), findsNothing);

      // The person's own folder is listed as it is, and opens as a folder.
      expect(find.text('data/'), findsOneWidget);
      expect(find.text('a.csv'), findsNothing);
      await tester.tap(find.text('data/'));
      await tester.pumpAndSettle();
      expect(find.text('a.csv'), findsOneWidget);
      expect(find.text('b.csv'), findsOneWidget);
      // There is only one view now.
      expect(find.byTooltip('Switch explorer view'), findsNothing);
    },
  );

  testWidgets(
    'the left pane has a navigator for the project, a search, its issues and its runs',
    (tester) async {
      await pumpApp(tester);
      await projects.create('Demo', '/work/demo');
      await tester.pumpAndSettle();
      expect(find.text('models/'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('navigator-find')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('find-field')), findsOneWidget);
      expect(find.text('models/'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('navigator-runs')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing has been run'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('navigator-issues')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('find-field')), findsNothing);
      expect(find.textContaining('Nothing has been run'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('navigator-project')));
      await tester.pumpAndSettle();
      expect(find.text('models/'), findsOneWidget);
    },
  );

  testWidgets(
    'clicking the project opens its editor, and the arrow only folds the tree',
    (tester) async {
      await pumpApp(tester);
      await projects.create('Demo', '/work/demo');
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsNothing);

      // The arrow folds the tree and opens nothing.
      final arrow = find.descendant(
        of: find.ancestor(
          of: find.text('Demo/'),
          matching: find.byType(HoverBuilder),
        ),
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      );
      await tester.tap(arrow.first);
      await tester.pumpAndSettle();
      expect(find.text('artifacts/'), findsNothing);
      expect(find.text('Default model format'), findsNothing);

      // The project's own row opens its editor.
      await tester.tap(find.text('Demo/'));
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsOneWidget);
    },
  );

  testWidgets(
    'the jump bar names where an editor is, and goes back and forward through the editors',
    (tester) async {
      await pumpApp(tester);
      await projects.create('Demo', '/work/demo');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('jump-bar')), findsOneWidget);
      // On the Overview: the project, then the Overview.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('jump-bar')),
          matching: find.text('Overview'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Demo/'));
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('jump-bar')),
          matching: find.text('Settings'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('jump-back')));
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('jump-forward')));
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsOneWidget);

      // A step of the path lists its siblings: the project's editors.
      await tester.tap(find.byKey(const ValueKey('jump-segment-0')));
      await tester.pumpAndSettle();
      expect(find.text('Project settings  ✓'), findsOneWidget);
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(find.text('Default model format'), findsNothing);
    },
  );

  testWidgets(
    'the right pane has Details, Help for the open editor, and the History of what was run on it',
    (tester) async {
      await pumpApp(tester);
      await projects.create('Demo', '/work/demo');
      await tester.pumpAndSettle();
      expect(find.text('IDENTITY'), findsOneWidget, reason: 'Details is first');

      await tester.tap(find.byKey(const ValueKey('inspector-help')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-inspector')), findsOneWidget);
      expect(find.textContaining('The project at a glance'), findsOneWidget);
      expect(find.text('IDENTITY'), findsNothing);

      // Help follows the open editor.
      await tester.tap(find.text('Demo/'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Everything the project remembers about itself'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('inspector-history')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing has been run'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('inspector-details')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('help-inspector')), findsNothing);
    },
  );

  testWidgets(
    'the Details inspector says what the open workflow and preset are',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = quietLog();
      worker = WorkerManager(null);
      projects = ProjectsController(MemoryProjects(), log);
      await projects.load();
      final workflows = WorkflowsController(_OneWorkflow());
      final presets = PresetsController(_OnePreset());
      addTearDown(workflows.dispose);
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work/demo',
          models: ModelsController(MemoryArtifacts(), worker, log),
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
          workflows: workflows,
          presets: presets,
        ),
      );
      await projects.create('Demo', '/work/demo');
      await tester.pumpAndSettle();

      await tester.tap(find.text('nightly'));
      await tester.pumpAndSettle();
      expect(find.text('WORKFLOW'), findsOneWidget);
      expect(find.text('2 steps · 1 training · 1 evaluation'), findsOneWidget);
      expect(
        find.text('IDENTITY'),
        findsNothing,
        reason: 'not the project’s facts',
      );

      await tester.tap(find.text('train · quick'));
      await tester.pumpAndSettle();
      expect(find.text('PRESET'), findsOneWidget);
      expect(find.text('SETTINGS'), findsOneWidget);
      expect(find.text('WORKFLOW'), findsNothing);

      // Anything else is the project again.
      await tester.tap(find.text('Overview').first);
      await tester.pumpAndSettle();
      expect(find.text('IDENTITY'), findsOneWidget);
    },
  );

  testWidgets('panel splitter shows centered drag indicator on hover', (
    tester,
  ) async {
    await pumpApp(tester);
    await projects.create('Demo', '/work/demo');
    await tester.pumpAndSettle();

    final splitter = find
        .byWidgetPredicate(
          (w) =>
              w is MouseRegion && w.cursor == SystemMouseCursors.resizeColumn,
        )
        .first;
    final indicator = find.descendant(
      of: splitter,
      matching: find.byType(AnimatedOpacity),
    );
    expect(tester.widget<AnimatedOpacity>(indicator).opacity, 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(splitter));
    await tester.pumpAndSettle();

    expect(tester.widget<AnimatedOpacity>(indicator).opacity, 1);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(indicator).opacity, 0);
  });
}

class _OneWorkflow implements WorkflowsBackend {
  @override
  Future<WorkflowListing> list(String projectId) async => WorkflowListing([
    WorkflowDef(
      name: 'nightly',
      steps: [
        WorkflowStep(id: 'fit', kind: 'train'),
        WorkflowStep(id: 'score', kind: 'evaluate', needs: ['fit']),
      ],
    ),
  ], const []);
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

class _OnePreset implements PresetsBackend {
  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async => (
    presets: [
      Preset(kind: 'train', name: 'quick', config: {'epochs': 2}),
    ],
    problems: const <String>[],
  );
  @override
  Future<void> save(String projectId, Preset preset) async {}
  @override
  Future<void> delete(String projectId, String kind, String name) async {}
}
