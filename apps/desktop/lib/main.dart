import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/window_manager.dart';
import 'core/log.dart';
import 'core/persistence/database.dart';
import 'core/persistence/sqlite_repositories.dart';
import 'features/models/models_controller.dart';
import 'features/projects/projects_controller.dart';
import 'features/tasks/tasks_controller.dart';
import 'theme/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _start();
  } on Exception catch (error, stack) {
    debugPrint('startup failed: $error\n$stack');
    runApp(const _StartupFailure());
  } on StateError catch (error) {
    debugPrint('startup failed: $error');
    runApp(const _StartupFailure());
  }
}

Future<void> _start() async {
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);
  final log = LogStore(directory: Directory(p.join(support.path, 'logs')));
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    log.record('error', 'ui', 'INTERNAL_ERROR', details.exceptionAsString());
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log.record('error', 'app', 'INTERNAL_ERROR', '$error\n$stack');
    return true;
  };

  final database = await openMetadataDatabase(
    p.join(support.path, 'metadata.db'),
  );
  // Searching parent folders for a worker would execute whatever is found
  // there, so release builds rely on explicit environment variables.
  final worker = WorkerManager(
    WorkerConfig.discover(
      searchFrom: kReleaseMode
          ? const []
          : [p.dirname(Platform.resolvedExecutable), Directory.current.path],
    ),
    onLog: log.add,
  );
  final projects = ProjectsController(SqliteProjectRepository(database), log);
  final tasks = TasksController(SqliteTaskRepository(database), worker, log);
  final models = ModelsController(
    SqliteArtifactRepository(database),
    worker,
    log,
  );
  final themeController = ThemeController();
  const windowController = DesktopWindowController();
  await tasks.load();
  await projects.load();

  AppLifecycleListener(
    onExitRequested: () async {
      await worker.stop();
      await database.close();
      return AppExitResponse.exit;
    },
  );

  runApp(
    MlStudioApp(
      windowController: windowController,
      projects: projects,
      tasks: tasks,
      log: log,
      pickDirectory: () => getDirectoryPath(confirmButtonText: 'Use folder'),
      models: models,
      pickModelFile: () async => (await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'ONNX models', extensions: ['onnx']),
        ],
      ))?.path,
      themeController: themeController,
    ),
  );
  // The UI is usable while the worker starts.
  await worker.start();
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text(
            'ML Studio could not open its local data. '
            'See the console output for details.',
          ),
        ),
      ),
    );
  }
}
