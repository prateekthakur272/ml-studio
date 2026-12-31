import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/core/persistence/workspace_state.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/navigator/navigator_strip.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/utils/app_metadata.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

const _root = '/work/demo';

void main() {
  setUp(() => AppMetadata.debugSet(version: '1.0.0', build: '1'));
  tearDown(AppMetadata.reset);

  Future<ProjectsController> openProject() async {
    final repository = MemoryProjects();
    await repository.register(_root);
    final projects = ProjectsController(repository, quietLog());
    await projects.load();
    await projects.open('p0');
    return projects;
  }

  Future<void> launch(WidgetTester tester, ProjectsController projects) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    final worker = WorkerManager(null);
    await tester.pumpWidget(
      MlStudioApp(
        projects: projects,
        tasks: TasksController(MemoryTasks(), worker, log),
        log: log,
        pickDirectory: () async => '/work',
        models: ModelsController(MemoryArtifacts(), worker, log),
        pickModelFile: () async => null,
        windowController: const DesktopWindowController(nativeChrome: false),
        services: FakeServices().services,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> quit(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  NavigatorTab navigator(WidgetTester tester) =>
      tester.widget<NavigatorStrip>(find.byType(NavigatorStrip)).current;

  testWidgets(
    'the navigator, the open editors and the editor section come back',
    (tester) async {
      await launch(tester, await openProject());
      expect(navigator(tester), NavigatorTab.project);
      await tester.tap(find.byKey(const ValueKey('navigator-runs')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('project-settings')),
      );
      await tester.tap(find.byKey(const ValueKey('project-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-section-python')));
      await tester.pumpAndSettle();
      expect(find.text('Python version'), findsOneWidget);
      await quit(tester);

      // What was kept: in the app's folder, naming the editors, never a path of the project's files.
      final saved = WorkspaceStore(_root).load()!;
      expect(saved.navigator, 'runs');
      expect(saved.section, 'python');
      expect(saved.openTabs, contains('project-editor'));

      // The next launch finds it all as it was left.
      await launch(tester, await openProject());
      expect(navigator(tester), NavigatorTab.runs);
      expect(find.text('Python version'), findsOneWidget);
    },
  );

  testWidgets('a project that was never opened before starts plain', (
    tester,
  ) async {
    await launch(tester, await openProject());
    expect(navigator(tester), NavigatorTab.project);
    expect(find.text('Python version'), findsNothing);
  });

  testWidgets('a damaged file is set aside and the project still opens', (
    tester,
  ) async {
    final store = WorkspaceStore(_root);
    store.file.parent.createSync(recursive: true);
    store.file.writeAsStringSync('{ nope');
    await launch(tester, await openProject());
    expect(navigator(tester), NavigatorTab.project);
    expect(File('${store.file.path}.corrupt').existsSync(), isTrue);
  });

  testWidgets('saved editors that are gone from the project are not reopened', (
    tester,
  ) async {
    WorkspaceStore(_root)
      ..save(
        const WorkspaceState(
          openTabs: [
            'overview',
            'model:gone',
            'workflow:nothing',
            'notebook:/work/demo/notebooks/missing.ipynb',
            'project-editor',
          ],
          activeTab: 'model:gone',
        ),
      )
      ..flush();
    await launch(tester, await openProject());
    // Only the ones that exist: the Overview (it has no close button) and the project editor.
    expect(find.byKey(const ValueKey('tab-overview')), findsOneWidget);
    expect(find.byKey(const ValueKey('tab-project-editor')), findsOneWidget);
    expect(find.byTooltip('Close tab'), findsOneWidget);
  });

  testWidgets('nothing is written into the project folder', (tester) async {
    final project = Directory.systemTemp.createTempSync('mlsproj');
    addTearDown(() => project.deleteSync(recursive: true));
    final repository = MemoryProjects();
    await repository.register(project.path);
    final projects = ProjectsController(repository, quietLog());
    await projects.load();
    await projects.open('p0');
    await launch(tester, projects);
    await tester.tap(find.byKey(const ValueKey('navigator-runs')));
    await tester.pumpAndSettle();
    await quit(tester);
    expect(project.listSync(), isEmpty);
    expect(WorkspaceStore(project.path).file.existsSync(), isTrue);
  });
}
