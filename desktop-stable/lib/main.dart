import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart' show Dataset;
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/app_services.dart';
import 'app/window_persistence.dart';
import 'app/window_manager.dart';
import 'components/illustrations.dart';
import 'core/log.dart';
import 'core/persistence/database.dart';
import 'core/persistence/legacy_migration.dart';
import 'core/persistence/sqlite_repositories.dart';
import 'core/storage/preferences.dart';
import 'core/updates/update_checker.dart';
import 'features/evaluations/evaluation_backend.dart';
import 'features/evaluations/evaluations_controller.dart';
import 'features/notebooks/notebook_backend.dart';
import 'features/packages/packages_backend.dart';
import 'features/packages/packages_controller.dart';
import 'features/notebooks/notebooks_controller.dart';
import 'features/training/training_backend.dart';
import 'features/training/training_controller.dart';
import 'features/datasets/dataset_backend.dart';
import 'features/datasets/datasets_controller.dart';
import 'features/models/model_backend.dart';
import 'features/models/model_formats.dart';
import 'features/models/models_controller.dart';
import 'features/projects/projects_controller.dart';
import 'features/projects/session_tracker.dart';
import 'features/tasks/tasks_controller.dart';
import 'features/updates/update_controller.dart';
import 'theme/theme.dart';
import 'utils/app_metadata.dart';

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

  await migrateLegacyData(support, log: log);
  await AppMetadata.load();
  final preferences = Preferences(PreferencesStore(support, log));
  const windowController = DesktopWindowController();
  // Restore the window before the slower startup work so it does not jump.
  final windowPersistence = WindowPersistence(
    windowController,
    preferences,
    log,
  );
  await windowPersistence.start();

  final database = await openMetadataDatabase(
    p.join(support.path, 'metadata.db'),
  );
  // The host (crates/studio-host) runs in this process. Everything that reaches the Python runtime goes through it,
  // with its sandbox and permissions. Release builds look only beside the app or at ML_STUDIO_BRIDGE, since
  // searching parent folders would load whatever is found there.
  final hostLibrary = discoverHostLibrary(
    executableDirectory: p.dirname(Platform.resolvedExecutable),
    searchFrom: kReleaseMode
        ? const []
        : [p.dirname(Platform.resolvedExecutable), Directory.current.path],
  );
  HostClient? host;
  if (hostLibrary != null) {
    try {
      host = HostClient.start(
        library: hostLibrary,
        dataDir: p.join(support.path, 'host'),
      );
    } on Object catch (error) {
      log.record('error', 'host', 'HOST_START_FAILED', '$error');
    }
  } else {
    log.record(
      'error',
      'host',
      'HOST_MISSING',
      'libmlstudio_bridge was not found (build crates/studio-bridge or set ML_STUDIO_BRIDGE)',
    );
  }
  if (host == null) {
    throw StateError('The ML Studio host library was not found.');
  }
  final hostProjects = HostProjects(host);
  final worker = WorkerManager(host, projects: hostProjects, onLog: log.add);
  // The host's services start when a call needs them; this only checks that it answers.
  // The app's database lists the projects. Each project keeps its own data
  // in its folder.
  final databases = ProjectDatabases(database);
  final projects = ProjectsController(
    SqliteProjectRepository(database, databases: databases),
    log,
  );
  final tasks = TasksController(SqliteTaskRepository(databases), worker, log);
  final models = ModelsController(
    SqliteArtifactRepository(databases),
    worker,
    log,
    backend: HostModelBackend(worker, host, hostProjects),
  );
  final datasets = DatasetsController(
    SqliteDatasetRepository(databases),
    HostDatasetBackend(host, hostProjects),
    log,
    pickFolder: () => getDirectoryPath(confirmButtonText: 'Add dataset'),
    pickFile: () async => (await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'COCO or CSV', extensions: ['json', 'csv']),
      ],
    ))?.path,
  );
  final evaluations = EvaluationsController(
    SqliteEvaluationRepository(databases),
    HostEvaluationBackend(worker, host, hostProjects),
    datasets,
    models,
    log,
  );
  final training = TrainingController(
    SqliteTrainingRepository(databases),
    HostTrainingBackend(host, hostProjects),
    datasets,
    models,
    evaluations,
    log,
  );
  final notebooks = NotebooksController(
    HostNotebookBackend(host, hostProjects),
    log,
    // Where the project's datasets and models are, so its code can read them.
    extraReadable: (project) => [
      for (final d in datasets.datasetsOf(project.id) ?? const <Dataset>[])
        FileSystemEntity.isDirectorySync(d.path) ? d.path : p.dirname(d.path),
      for (final (artifact, _)
          in models.modelsOf(project.id) ?? const <ModelEntry>[])
        Uri.parse(artifact.uri).toFilePath(),
    ],
  );
  final packages = PackagesController(
    HostPackagesBackend(host, hostProjects),
    log,
    // Pythons that uv downloads, shared by projects (only the interpreter).
    pythonFolder: p.join(support.path, 'python'),
  );
  final themeController = ThemeController(preferences.settings.themeMode);
  themeController.addListener(
    () => preferences.updateSettings(
      (s) => s.copyWith(themeMode: themeController.mode),
    ),
  );
  final services = AppServices(
    log: log,
    dataDirectory: support,
    preferences: preferences,
    updates: UpdateController(
      checker: UpdateChecker(),
      preferences: preferences,
      currentVersion: () => AppMetadata.version,
      log: log,
    ),
  );
  await tasks.load();
  await projects.load();
  final session = SessionTracker(projects, preferences, log);
  await session.restore();
  session.start();

  AppLifecycleListener(
    onExitRequested: () async {
      session.dispose();
      windowPersistence.dispose();
      preferences.flush();
      await worker.stop();
      await host?.close();
      await databases.close();
      await database.close();
      return AppExitResponse.exit;
    },
  );

  runApp(
    MlStudioApp(
      datasets: datasets,
      evaluations: evaluations,
      training: training,
      notebooks: notebooks,
      packages: packages,
      windowController: windowController,
      projects: projects,
      tasks: tasks,
      log: log,
      pickDirectory: () => getDirectoryPath(confirmButtonText: 'Use folder'),
      models: models,
      pickModelFile: () async => (await openFile(
        acceptedTypeGroups: pickerTypeGroups(
          worker.info?.supportedFormats ?? const [],
        ),
      ))?.path,
      themeController: themeController,
      services: services,
    ),
  );
  // The UI is usable while the worker starts.
  await worker.start();
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: MlStudioTheme.makeTheme(false),
      home: PalScope(
        pal: MlStudioTheme.palFor(false),
        child: const Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Illustration(IllustrationKind.error, size: 120),
                SizedBox(height: 12),
                Text(
                  'ML Studio could not open its local data. '
                  'See the console output for details.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
