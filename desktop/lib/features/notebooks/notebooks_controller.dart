import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/sqlite_repositories.dart' show newId;
import 'notebook_backend.dart';
import 'notebook_controller.dart';
import 'notebook_file.dart';

const notebookTabPrefix = 'notebook:';

/// What may be added to a notebook environment besides the basics.
const optionalPackages = <(String, String)>[
  ('torch', 'PyTorch (large)'),
  ('torchvision', 'torchvision'),
  ('scikit-learn', 'scikit-learn'),
  ('scipy', 'SciPy'),
  ('seaborn', 'seaborn'),
  ('opencv-python-headless', 'OpenCV'),
  ('onnx', 'onnx'),
];

/// Where a project keeps what it has chosen for notebooks.
abstract interface class NotebookSettingsStore {
  Map<String, Object?> load(String projectRoot);
  void save(String projectRoot, Map<String, Object?> settings);
}

/// `<project>/.mlstudio/notebooks.json`.
class FileNotebookSettings implements NotebookSettingsStore {
  String _file(String root) => p.join(root, '.mlstudio', 'notebooks.json');

  @override
  Map<String, Object?> load(String projectRoot) {
    try {
      final decoded = jsonDecode(File(_file(projectRoot)).readAsStringSync());
      return decoded is Map<String, Object?> ? decoded : {};
    } on Object {
      return {};
    }
  }

  @override
  void save(String projectRoot, Map<String, Object?> settings) {
    try {
      final file = File(_file(projectRoot))..parent.createSync(recursive: true);
      File('${file.path}.part')
        ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(settings),
        )
        ..renameSync(file.path);
    } on FileSystemException {
      // A read-only folder only means the choice is not kept.
    }
  }
}

/// The notebooks of the app: which are open, which Python they use, which
/// are trusted to run, and the environment the app can make for them.
class NotebooksController extends ChangeNotifier {
  NotebooksController(
    this.backend,
    this._log, {
    required this.environmentFolder,
    NotebookSettingsStore? store,
    this.autosaveDelay = const Duration(seconds: 2),
  }) : _store = store ?? FileNotebookSettings();

  final NotebookBackend backend;
  final LogStore _log;

  /// Where the app makes the environment it offers.
  final String environmentFolder;
  final NotebookSettingsStore _store;
  final Duration autosaveDelay;

  final _open = <String, NotebookController>{};
  final _settings = <String, Map<String, Object?>>{};

  // -- opening ------------------------------------------------------------

  NotebookController? controller(String path) => _open[path];

  /// The controller of a notebook, made and loaded on first use.
  NotebookController open(Project project, String path) {
    final existing = _open[path];
    if (existing != null) return existing;
    final made = NotebookController(
      this,
      project,
      path,
      autosaveDelay: autosaveDelay,
    );
    _open[path] = made;
    made.load();
    return made;
  }

  void close(String path) {
    _open.remove(path)?.dispose();
  }

  void forgetProject(Project project) {
    for (final path in [..._open.keys]) {
      if (p.isWithin(project.rootPath, path)) close(path);
    }
    _settings.remove(project.rootPath);
  }

  /// A new empty notebook in the project's `notebooks` folder.
  String create(Project project, {String name = 'Untitled'}) {
    final folder = Directory(p.join(project.rootPath, 'notebooks'))
      ..createSync(recursive: true);
    final stem = name.replaceAll(RegExp(r'[^\w .-]+'), '-').trim();
    var target = File(
      p.join(folder.path, '${stem.isEmpty ? 'Untitled' : stem}.ipynb'),
    );
    for (var i = 1; target.existsSync(); i++) {
      target = File(p.join(folder.path, '$stem-$i.ipynb'));
    }
    target.writeAsStringSync(NotebookFile.blank().toJsonText());
    _log.record(
      'info',
      'notebooks',
      'NOTEBOOK_CREATED',
      p.basename(target.path),
    );
    return target.path;
  }

  /// A copy of a notebook beside it, without its outputs' run state: the
  /// cells and outputs are kept as saved. Returns the copy's path.
  String duplicate(String path) {
    final stem = p.basenameWithoutExtension(path);
    var target = File(p.join(p.dirname(path), '$stem copy.ipynb'));
    for (var i = 2; target.existsSync(); i++) {
      target = File(p.join(p.dirname(path), '$stem copy $i.ipynb'));
    }
    // What is on screen may be newer than the file: copy that.
    final open = _open[path];
    if (open != null && open.dirty && !open.conflict && open.file != null) {
      target.writeAsStringSync(open.file!.toJsonText());
    } else {
      File(path).copySync(target.path);
    }
    _log.record(
      'info',
      'notebooks',
      'NOTEBOOK_COPIED',
      p.basename(target.path),
    );
    return target.path;
  }

  // -- what a project chose ----------------------------------------------

  Map<String, Object?> _of(Project project) => _settings.putIfAbsent(
    project.rootPath,
    () => _store.load(project.rootPath),
  );

  void _keep(Project project) {
    _store.save(project.rootPath, _of(project));
    notifyListeners();
  }

  String get defaultPython => p.join(
    environmentFolder,
    Platform.isWindows ? 'Scripts' : 'bin',
    Platform.isWindows ? 'python.exe' : 'python',
  );

  bool get defaultEnvironmentExists => File(defaultPython).existsSync();

  /// The Python the project chose, else the app's environment, else none.
  String? pythonFor(Project project) {
    final chosen = _of(project)['python'];
    if (chosen is String && chosen.isNotEmpty && File(chosen).existsSync()) {
      return chosen;
    }
    return defaultEnvironmentExists ? defaultPython : null;
  }

  /// The one the project chose itself, if any, even when it is gone.
  String? chosenPython(Project project) => _of(project)['python'] as String?;

  void setPython(Project project, String? python) {
    final settings = _of(project);
    if (python == null || python.trim().isEmpty) {
      settings.remove('python');
    } else {
      settings['python'] = python.trim();
    }
    _keep(project);
  }

  String _relative(Project project, String path) =>
      p.isWithin(project.rootPath, path)
      ? p.relative(path, from: project.rootPath)
      : path;

  bool isTrusted(Project project, String path) {
    final list = _of(project)['trusted'];
    return list is List && list.contains(_relative(project, path));
  }

  Future<void> trust(Project project, String path) async {
    final settings = _of(project);
    final list = [...(settings['trusted'] as List? ?? const [])];
    final entry = _relative(project, path);
    if (!list.contains(entry)) list.add(entry);
    settings['trusted'] = list;
    _log.record('info', 'notebooks', 'NOTEBOOK_TRUSTED', entry);
    _keep(project);
  }

  /// Variables the kernel can read to find the project's things.
  Map<String, String> environmentOf(Project project) => {
    'MLSTUDIO_PROJECT': project.rootPath,
    'MLSTUDIO_MODELS': p.join(project.rootPath, 'models'),
    'MLSTUDIO_RUNS': p.join(project.rootPath, 'runs'),
  };

  // -- the environment the app can make -----------------------------------

  /// `idle`, `creating`, `failed` or `done`.
  String envStatus = 'idle';
  double envProgress = 0;
  final envLog = <String>[];
  String? envError;
  String? _envTask;

  Future<String?> createEnvironment(List<String> packages) async {
    if (envStatus == 'creating') return null;
    envStatus = 'creating';
    envProgress = 0;
    envError = null;
    envLog.clear();
    final id = _envTask = newId();
    notifyListeners();
    String? python;
    try {
      await for (final update in backend.createEnvironment(
        id,
        environmentFolder,
        packages,
      )) {
        if (update.progress case final value?) envProgress = value;
        if (update.log case final line?) {
          envLog.add(line);
          if (envLog.length > 200) envLog.removeAt(0);
        }
        switch (update.status) {
          case TaskStatus.completed:
            python = update.output;
          case TaskStatus.failed:
            envError = update.error ?? 'The environment could not be made.';
          case TaskStatus.cancelled:
            envError = 'Cancelled.';
          default:
        }
        notifyListeners();
      }
    } on AppError catch (error) {
      envError = error.message;
    }
    _envTask = null;
    envStatus = python != null && envError == null ? 'done' : 'failed';
    if (python == null && envError == null) {
      envError = 'The worker stopped before the environment was ready.';
    }
    _log.record(
      envStatus == 'failed' ? 'error' : 'info',
      'notebooks',
      'NOTEBOOK_ENV_${envStatus.toUpperCase()}',
      envError ?? 'ready',
    );
    notifyListeners();
    return envStatus == 'done' ? python : null;
  }

  Future<void> cancelEnvironment() async {
    final task = _envTask;
    if (task != null) await backend.cancelTask(task);
  }

  @override
  void dispose() {
    for (final controller in _open.values) {
      controller.dispose();
    }
    _open.clear();
    super.dispose();
  }
}
