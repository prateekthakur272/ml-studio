import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/components/inspector.dart';
import 'package:ml_studio_desktop/components/layout.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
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
    expect(find.byTooltip('Switch explorer view'), findsOneWidget);
    expect(find.text('Project'), findsWidgets);
    expect(find.text('models'), findsOneWidget);
    expect(find.text('No models — Import…'), findsOneWidget);
    expect(find.text('PROJECT FILES'), findsNothing);
    expect(find.text('.mlstudio/project.json'), findsNothing);
    // The settings are folded away until asked for.
    expect(find.text('Project Configuration & Properties'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('project-settings')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('project-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Default Import Mode'), findsOneWidget);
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
    expect(find.byTooltip('Close tab'), findsOneWidget);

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
    expect(find.text('No warnings'), findsOneWidget);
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
    await tester.ensureVisible(find.text('Delete project'));
    await tester.pump();
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();
    expect(projects.projects, hasLength(1));
    await tester.tap(find.text('Delete'));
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
    expect(find.byTooltip('Switch explorer view'), findsNothing);
    expect(find.text('models'), findsNothing);
  });

  testWidgets('side pane switches between Project view and Files view', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('ml360_explorer_');
    addTearDown(() => temp.deleteSync(recursive: true));

    await pumpApp(tester);
    await projects.create('Demo', temp.path);
    final root = projects.projects.single.rootPath;
    Directory('$root/.mlstudio').createSync(recursive: true);
    Directory('$root/artifacts').createSync(recursive: true);
    File('$root/.mlstudio/config.json').writeAsStringSync('{}');
    File('$root/.mlstudio/project.json').writeAsStringSync('{}');
    await tester.pumpAndSettle();

    // Default Project view shows virtual Overview + models, not raw disk entries.
    expect(find.text('models'), findsOneWidget);
    expect(find.text('.mlstudio'), findsNothing);

    // Open view switcher menu and pick Files.
    await tester.tap(find.byTooltip('Switch explorer view'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    expect(find.text('.mlstudio'), findsOneWidget);
    expect(find.text('artifacts'), findsOneWidget);

    await tester.tap(find.text('.mlstudio'));
    await tester.pumpAndSettle();
    expect(find.text('config.json'), findsOneWidget);
    expect(find.text('project.json'), findsOneWidget);

    // Switch back to Project view.
    await tester.tap(find.byTooltip('Switch explorer view'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Project').last);
    await tester.pumpAndSettle();
    expect(find.text('models'), findsOneWidget);
    expect(find.text('config.json'), findsNothing);
  });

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
