import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../core/log.dart';
import '../../core/persistence/project_env.dart';
import '../../core/persistence/file_repositories.dart' show newId;
import 'package_models.dart';
import 'packages_backend.dart';

const packagesTabPrefix = 'packages:';

/// What can be added when an environment is made, besides the basics.
const optionalPackages = <(String, String)>[
  ('torch', 'PyTorch (large)'),
  ('torchvision', 'torchvision'),
  ('scikit-learn', 'scikit-learn'),
  ('scipy', 'SciPy'),
  ('seaborn', 'seaborn'),
  ('opencv-python-headless', 'OpenCV'),
  ('onnx', 'onnx'),
];

/// Packages that stay: a notebook has no kernel without them.
const requiredPackages = {'ipykernel'};

/// What is known about one project's environment.
class ProjectPackages {
  bool loaded = false;

  /// The environment exists and can run notebooks.
  bool ready = false;
  String python = '';
  String pythonVersion = '';
  List<InstalledPackage> packages = const [];

  /// What is going on (`Adding pandas`), or null when idle.
  String? busy;
  double progress = 0;
  final log = <String>[];
  String? error;

  List<FoundPackage> results = const [];
  String searchedFor = '';
  String searchNote = '';
  bool searching = false;

  /// Packages changed, so a kernel that is running has the old ones.
  bool kernelsStale = false;

  bool isInstalled(String name) =>
      packages.any((p) => normalisedName(p.name) == normalisedName(name));

  bool isDirect(String name) => packages.any(
    (p) => p.direct && normalisedName(p.name) == normalisedName(name),
  );
}

/// The Python packages of each project: the environment each has, what is in
/// it, and changing it.
class PackagesController extends ChangeNotifier {
  PackagesController(this.backend, this._log, {this.pythonFolder});

  final PackagesBackend backend;
  final LogStore _log;

  /// Where the Pythons uv downloads are kept: shared by projects, since a
  /// Python is only an interpreter. Packages never are.
  final String? pythonFolder;

  final _byProject = <String, ProjectPackages>{};
  final _tasks = <String, String>{};
  final _searchGeneration = <String, int>{};

  ProjectPackages of(Project project) =>
      _byProject.putIfAbsent(project.id, ProjectPackages.new);

  Map<String, Object?> _config(Project project, [Map<String, Object?>? more]) =>
      {'project': project.rootPath, 'python_dir': ?pythonFolder, ...?more};

  /// Reads what the project has now. Cheap: nothing is changed.
  Future<void> load(Project project) async {
    final state = of(project);
    if (state.busy != null) return;
    try {
      final details = await _finish(project, envList, _config(project));
      _apply(state, details);
      state.error = null;
    } on AppError catch (error) {
      state.error = error.message;
    }
    state.loaded = true;
    notifyListeners();
  }

  /// Makes the environment, with these extra packages.
  Future<bool> create(Project project, {List<String> extras = const []}) =>
      _change(
        project,
        'Creating the environment',
        envSync,
        _config(project, {'packages': extras}),
      );

  /// Installs exactly what the lock says, again (after the files were changed
  /// by hand, or on another machine).
  Future<bool> sync(Project project) =>
      _change(project, 'Reinstalling the packages', envSync, _config(project));

  Future<bool> add(Project project, List<String> requirements) => _change(
    project,
    'Adding ${requirements.join(', ')}',
    envAdd,
    _config(project, {'requirements': requirements}),
  );

  Future<bool> remove(Project project, List<String> names) => _change(
    project,
    'Removing ${names.join(', ')}',
    envRemove,
    _config(project, {'names': names}),
  );

  Future<bool> _change(
    Project project,
    String what,
    String type,
    Map<String, Object?> configuration,
  ) async {
    final state = of(project);
    if (state.busy != null) return false;
    state
      ..busy = what
      ..progress = 0
      ..error = null
      ..log.clear();
    notifyListeners();
    var worked = false;
    try {
      final details = await _finish(
        project,
        type,
        configuration,
        onUpdate: (update) {
          if (update.progress case final value?) state.progress = value;
          if (update.log case final line?) {
            state.log.add(line);
            if (state.log.length > 200) state.log.removeAt(0);
          }
          notifyListeners();
        },
      );
      _apply(state, details);
      if (type != envSync || state.packages.isNotEmpty) {
        state.kernelsStale = true;
      }
      worked = true;
      _log.record('info', 'packages', 'PACKAGES_CHANGED', what);
    } on AppError catch (error) {
      state.error = error.message;
      _log.record('error', 'packages', 'PACKAGES_FAILED', error.message);
    }
    state.busy = null;
    state.loaded = true;
    _tasks.remove(project.id);
    notifyListeners();
    return worked;
  }

  void _apply(ProjectPackages state, Map<String, Object?> details) {
    if (details['ready'] != null) {
      state
        ..ready = details['ready'] == true
        ..python = '${details['python'] ?? ''}'
        ..pythonVersion = '${details['python_version'] ?? ''}'
        ..packages = [
          for (final item in details['packages'] as List? ?? const [])
            InstalledPackage.fromJson((item as Map).cast<String, Object?>()),
        ];
    }
  }

  /// Runs a task and returns what it reported. Throws [AppError] when it
  /// fails or is cancelled.
  Future<Map<String, Object?>> _finish(
    Project project,
    String type,
    Map<String, Object?> configuration, {
    void Function(TaskUpdate update)? onUpdate,
  }) async {
    final id = newId();
    if (type != envList && type != envSearch) _tasks[project.id] = id;
    Map<String, Object?>? done;
    await for (final update in backend.run(id, type, configuration)) {
      onUpdate?.call(update);
      switch (update.status) {
        case TaskStatus.completed:
          done = update.details ?? const {};
        case TaskStatus.failed:
          throw AppError(
            ErrorCode.internalError,
            update.error ?? 'The change failed.',
            component: 'packages',
          );
        case TaskStatus.cancelled:
          throw AppError(
            ErrorCode.taskCancelled,
            'Cancelled.',
            component: 'packages',
          );
        default:
      }
    }
    if (done == null) {
      throw AppError(
        ErrorCode.workerDisconnected,
        'The worker stopped before it finished.',
        component: 'packages',
        recoverable: true,
      );
    }
    return done;
  }

  /// Stops the change that is going on.
  Future<void> cancel(Project project) async {
    final task = _tasks[project.id];
    if (task != null) await backend.cancel(task);
  }

  /// Looks for packages. Only the latest search counts: a slow answer to an
  /// earlier one is dropped.
  Future<void> search(Project project, String query) async {
    final state = of(project);
    final text = query.trim();
    final generation = (_searchGeneration[project.id] ?? 0) + 1;
    _searchGeneration[project.id] = generation;
    if (text.length < 2) {
      state
        ..results = const []
        ..searchedFor = ''
        ..searchNote = ''
        ..searching = false;
      notifyListeners();
      return;
    }
    state.searching = true;
    notifyListeners();
    try {
      final details = await _finish(
        project,
        envSearch,
        _config(project, {'query': text}),
      );
      if (_searchGeneration[project.id] != generation) return;
      state
        ..results = [
          for (final item in details['results'] as List? ?? const [])
            FoundPackage.fromJson((item as Map).cast<String, Object?>()),
        ]
        ..searchedFor = text
        ..searchNote = '${details['note'] ?? ''}';
    } on AppError catch (error) {
      if (_searchGeneration[project.id] != generation) return;
      state
        ..results = const []
        ..searchedFor = text
        ..searchNote = error.message;
    }
    state.searching = false;
    notifyListeners();
  }

  /// The package sources of the project's own `uv.toml`.
  PackageSources sourcesOf(Project project) =>
      PackageSources.read(project.rootPath);

  void saveSources(Project project, PackageSources sources) {
    sources.write(project.rootPath);
    _log.record('info', 'packages', 'SOURCES_CHANGED', project.name);
    notifyListeners();
  }

  /// The kernels have been dealt with.
  void kernelsRestarted(Project project) {
    of(project).kernelsStale = false;
    notifyListeners();
  }

  void forget(Project project) {
    _byProject.remove(project.id);
    notifyListeners();
  }
}
