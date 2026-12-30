import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/projects/project_explorer.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/commands/app_command.dart';
import 'package:ml_studio_desktop/app/commands/menu_model.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/models/model_view.dart';
import 'package:ml_studio_desktop/features/models/model_view_controller.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:material_ui/material_ui.dart';

import 'model_fixture.dart';
import 'support.dart';

/// A row of the side pane, which is what these tests mean to click.
Finder inExplorer(String text) => find.descendant(
  of: find.byType(ProjectExplorer),
  matching: find.text(text),
);

void main() {
  late FakeServices fake;
  late MemoryArtifacts artifacts;

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    final worker = WorkerManager(null);
    final repository = MemoryProjects();
    await repository.create(name: 'Demo', rootPath: '/work/demo');
    final projects = ProjectsController(repository, log);
    await projects.load();
    await projects.open('p0');
    artifacts = MemoryArtifacts();
    final now = DateTime.utc(2026);
    artifacts.items.add((
      Artifact(
        id: 'a1',
        projectId: 'p0',
        displayName: 'resnet.onnx',
        uri: 'file:///work/demo/resnet.onnx',
        format: 'onnx',
        artifactKind: 'complete',
        sizeBytes: 1024,
        createdAt: now,
        availabilityStatus: 'available',
      ),
      ModelRecord(
        id: 'm1',
        projectId: 'p0',
        artifactId: 'a1',
        name: 'resnet',
        supportLevel: 'full',
        createdAt: now,
        nodeCount: 3,
      ),
    ));
    fake = FakeServices();
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => '/work',
        models: ModelsController(artifacts, worker, log),
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: fake.services,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the command is in the Runtime menu and gated on a model', (
    tester,
  ) async {
    expect(kCommandsById[Cmd.playgroundOpen]!.title, 'Open in Playground');
    final inRuntimeMenu = kMacMenus
        .firstWhere((m) => m.label == 'Runtime')
        .items
        .whereType<MenuCommand>()
        .any((c) => c.id == Cmd.playgroundOpen);
    expect(inRuntimeMenu, isTrue);
    await pumpApp(tester);
    // On the overview there is no model to open.
    expect(fake.services.commands.isEnabled(Cmd.playgroundOpen), isFalse);
  });

  testWidgets('the command opens a Playground tab for the active model', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(inExplorer('resnet.onnx'));
    await tester.pumpAndSettle();
    expect(fake.services.commands.isEnabled(Cmd.playgroundOpen), isTrue);
    expect(find.byType(PlaygroundView), findsNothing);

    expect(fake.services.commands.run(Cmd.playgroundOpen), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(PlaygroundView), findsOneWidget);
    expect(find.byKey(const ValueKey('tab-play:a1')), findsOneWidget);
    expect(find.text('Playground: resnet.onnx'), findsWidgets);
    // The runtime was asked to start and cannot here (no host): the tab says why and offers Settings.
    expect(find.text('The worker cannot run models yet'), findsOneWidget);
    expect(find.textContaining('host library'), findsWidgets);

    // Running the command again focuses the same tab instead of adding one.
    expect(fake.services.commands.run(Cmd.playgroundOpen), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-play:a1')), findsOneWidget);

    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaygroundView), findsNothing);
    expect(find.text('Settings'), findsWidgets);
  });

  testWidgets('the model viewer toolbar has a Playground button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ModelViewController(
      () async => utf8.encode(jsonEncode(sampleIr())),
    );
    await tester.runAsync(controller.load);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModelView(
            controller: controller,
            onOpenPlayground: () => opened++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('open-playground')));
    expect(opened, 1);
    // Without a callback the button is absent.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ModelView(controller: controller)),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('open-playground')), findsNothing);
  });

  testWidgets('the model card opens it, and closing the model tab '
      'closes the playground', (tester) async {
    await pumpApp(tester);
    await tester.tap(inExplorer('resnet.onnx'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-model:a1')), findsOneWidget);
    // Open from the model card on the overview.
    await tester.tap(find.byKey(const ValueKey('tab-overview')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byTooltip('Try the model on your own input'),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Try the model on your own input'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-play:a1')), findsOneWidget);

    final closeButtons = find.descendant(
      of: find.byKey(const ValueKey('tab-model:a1')),
      matching: find.byTooltip('Close tab'),
    );
    await tester.tap(closeButtons);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-model:a1')), findsNothing);
    expect(find.byKey(const ValueKey('tab-play:a1')), findsNothing);
    expect(find.byType(PlaygroundView), findsNothing);
  });

  testWidgets('closing the playground tab alone keeps the model tab', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(inExplorer('resnet.onnx'));
    await tester.pumpAndSettle();
    fake.services.commands.run(Cmd.playgroundOpen);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('tab-play:a1')),
        matching: find.byTooltip('Close tab'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tab-play:a1')), findsNothing);
    expect(find.byKey(const ValueKey('tab-model:a1')), findsOneWidget);
  });
}
