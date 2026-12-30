// The real app on a desktop device: real window, worker and files.
// Pass --dart-define=SCREENSHOT_DIR=/some/dir to save images of each step.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/file_repositories.dart';
import 'package:ml_studio_desktop/core/persistence/project_app_files.dart';
import 'package:ml_studio_desktop/features/models/model_backend.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const _screenshots = String.fromEnvironment('SCREENSHOT_DIR');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('imports an ONNX model and explores its graph', (tester) async {
    final directory = Directory.systemTemp.createTempSync('mls-e2e');
    ProjectAppFiles.configure(Directory('${directory.path}/app'));
    final library = discoverHostLibrary(
      searchFrom: [
        File(Platform.resolvedExecutable).parent.path,
        Directory.current.path,
      ],
    )!;
    final host = HostClient.start(
      library: library,
      dataDir: '${directory.path}/host',
    );
    final hostProjects = HostProjects(host);
    // Model files to import: pass --dart-define=FIXTURES=<folder>.
    const fixtures = String.fromEnvironment('FIXTURES');
    expect(fixtures, isNotEmpty, reason: 'pass --dart-define=FIXTURES=...');
    var fixture = 'tiny_cnn.onnx';

    final log = LogStore();
    final worker = WorkerManager(host, projects: hostProjects, onLog: log.add);
    final repository = HostProjectRepository(host.call);
    final projects = ProjectsController(repository, log);
    final tasks = TasksController(
      FileTaskRepository(repository.rootOf),
      worker,
      log,
    );
    final backend = HostModelBackend(worker, host, hostProjects);
    final models = ModelsController(
      SpecArtifactRepository(host.call, repository.rootOf, backend.inspect),
      worker,
      log,
      backend: backend,
    );
    addTearDown(() async {
      await worker.dispose();
      directory.deleteSync(recursive: true);
    });
    await projects.load();
    await worker.start();

    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MlStudioApp(
          projects: projects,
          tasks: tasks,
          models: models,
          log: log,
          pickDirectory: () async => directory.path,
          pickModelFile: () async =>
              File('$fixtures/$fixture').resolveSymbolicLinksSync(),
        ),
      ),
    );

    Future<void> until(Finder finder) async {
      for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsWidgets);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> tap(Finder finder) async {
      await until(finder);
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> screenshot(String name) async {
      if (_screenshots.isEmpty) return;
      await tester.pump(const Duration(milliseconds: 400));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_screenshots/$name.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> importModel(String name) async {
      fixture = name;
      await tap(find.text('Import model').first);
      await tap(find.text('Copy into project'));
      await until(find.widgetWithText(ListTile, name));
    }

    await tap(find.text('New project'));
    await tester.enterText(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
          .first,
      'End to end',
    );
    await tap(find.text('Choose folder'));
    await tap(find.text('Create'));
    await importModel('tiny_cnn.onnx');
    await importModel('branching.onnx');
    await screenshot('1-project');

    await tap(find.widgetWithText(ListTile, 'tiny_cnn.onnx'));
    await until(find.byType(GraphCanvas));
    await tap(find.widgetWithText(ListTile, 'Conv'));
    await until(find.text('Source name'));
    await screenshot('2-node');

    await tap(find.widgetWithText(InputChip, 'End to end'));
    await tap(find.widgetWithText(ListTile, 'branching.onnx'));
    await until(find.textContaining('warning(s)'));
    await tap(find.textContaining('warning(s)'));
    await tap(find.widgetWithText(ListTile, 'Mystery'));
    await screenshot('3-unknown-operator');
  });
}
