import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/project_app_files.dart';
import '../../core/persistence/project_env.dart';
import '../../core/persistence/project_sandbox.dart';
import 'notebook_backend.dart';
import 'notebook_controller.dart';
import 'notebook_file.dart';

const notebookTabPrefix = 'notebook:';

/// Where a project keeps what it has chosen for notebooks.
abstract interface class NotebookSettingsStore {
  Map<String, Object?> load(String projectRoot);
  void save(String projectRoot, Map<String, Object?> settings);
}

/// `notebooks.json` in the app's folder for the project (not in the project).
class FileNotebookSettings implements NotebookSettingsStore {
  String _file(String root) =>
      ProjectAppFiles.file(root, 'notebooks.json').path;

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

/// Where a project's sandbox policy is read and kept.
abstract interface class ProjectSandboxStore {
  ProjectSandbox read(String projectRoot);
  void write(String projectRoot, ProjectSandbox sandbox);
}

class FileProjectSandboxes implements ProjectSandboxStore {
  @override
  ProjectSandbox read(String projectRoot) => ProjectSandbox.read(projectRoot);

  @override
  void write(String projectRoot, ProjectSandbox sandbox) {
    try {
      sandbox.write(projectRoot);
    } on FileSystemException {
      // A read-only folder: the project keeps the closed policy.
    }
  }
}

/// The notebooks of the app: which are open, which Python they use, which
/// are trusted to run, and the environment the app can make for them.
class NotebooksController extends ChangeNotifier {
  NotebooksController(
    this.backend,
    this._log, {
    NotebookSettingsStore? store,
    ProjectSandboxStore? sandboxes,
    this.extraReadable,
    this.autosaveDelay = const Duration(seconds: 2),
  }) : _store = store ?? FileNotebookSettings(),
       _sandboxes = sandboxes ?? FileProjectSandboxes();

  final NotebookBackend backend;
  final LogStore _log;

  final NotebookSettingsStore _store;
  final ProjectSandboxStore _sandboxes;

  /// Folders a project's code needs to read that the project did not name:
  /// where its datasets and models are, if they are kept elsewhere.
  final Iterable<String> Function(Project project)? extraReadable;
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

  /// What is wrong with [name] as a notebook's name, or null when it is fine.
  static String? nameProblem(String name) {
    final text = name.trim();
    if (text.isEmpty) return 'Give the notebook a name.';
    if (text.length > 120) return 'That name is too long.';
    if (RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(text)) {
      return 'A name cannot contain / \\ : * ? " < > |';
    }
    if (text == '.' || text == '..') return 'Choose another name.';
    return null;
  }

  /// Renames the notebook file, keeping what belongs to it: the trust the user
  /// gave, and the open tab's edits (saved first). Its kernel is stopped, since
  /// kernels are told apart by the file's path. Returns the new path, or
  /// throws [FormatException] with words for the user.
  Future<String> rename(Project project, String path, String newName) async {
    final problem = nameProblem(newName);
    if (problem != null) throw FormatException(problem);
    var stem = newName.trim();
    if (stem.toLowerCase().endsWith('.ipynb')) {
      stem = stem.substring(0, stem.length - '.ipynb'.length).trimRight();
      if (stem.isEmpty) {
        throw const FormatException('Give the notebook a name.');
      }
    }
    final target = p.join(p.dirname(path), '$stem.ipynb');
    if (target == path) return path;
    // A different spelling of the same name (case) is a rename on a
    // case-insensitive disk, so only another file stops it.
    final clash = File(target);
    if (clash.existsSync() && !_sameFile(path, target)) {
      throw const FormatException('A notebook with that name already exists.');
    }
    final open = _open[path];
    if (open != null) {
      if (open.busy) {
        throw const FormatException(
          'Stop the running cells first (or wait for them), then rename.',
        );
      }
      await open.shutdownKernel();
      close(path); // saves what was typed
    }
    try {
      File(path).renameSync(target);
    } on FileSystemException {
      throw const FormatException('The notebook could not be renamed.');
    }
    final settings = _of(project);
    final trusted = [...(settings['trusted'] as List? ?? const [])];
    final before = _relative(project, path);
    if (trusted.remove(before)) {
      trusted.add(_relative(project, target));
      settings['trusted'] = trusted;
      _keep(project);
    }
    _log.record(
      'info',
      'notebooks',
      'NOTEBOOK_RENAMED',
      '${p.basename(path)} to ${p.basename(target)}',
    );
    notifyListeners();
    return target;
  }

  bool _sameFile(String a, String b) {
    try {
      return File(a).resolveSymbolicLinksSync().toLowerCase() ==
          File(b).resolveSymbolicLinksSync().toLowerCase();
    } on FileSystemException {
      return false;
    }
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

  /// The Python for the project's notebooks: the project's own environment,
  /// unless the user chose another Python for this project. There is no
  /// app-wide environment to fall back on: a project with neither has none.
  String? pythonFor(Project project) {
    final chosen = _of(project)['python'];
    if (chosen is String && chosen.isNotEmpty && File(chosen).existsSync()) {
      return chosen;
    }
    return ProjectEnv.exists(project.rootPath)
        ? ProjectEnv.pythonOf(project.rootPath)
        : null;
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

  // -- the project's sandbox -------------------------------------------------

  /// What the project lets its code do. The project's folder is always
  /// writable; this holds the network switch and the folders to read besides.
  ProjectSandbox sandboxOf(Project project) =>
      _sandboxes.read(project.rootPath);

  /// The policy as the worker takes it: the project's folder to change, and
  /// to read the folders it chose with those of its datasets and models.
  Map<String, Object?> sandboxRequest(Project project) {
    final policy = sandboxOf(project);
    final readable = <String>{
      ...policy.readable,
      ...?extraReadable?.call(project),
    };
    return {
      'network': policy.network,
      'readable': readable.toList()..sort(),
      'writable': [project.rootPath],
    };
  }

  /// Changes the project's policy. Kernels already running keep the old one,
  /// so they are stopped; the next run starts one under the new.
  Future<void> setSandbox(Project project, ProjectSandbox sandbox) async {
    _sandboxes.write(project.rootPath, sandbox);
    _log.record(
      'info',
      'notebooks',
      'SANDBOX_CHANGED',
      'network ${sandbox.network ? 'on' : 'off'}, '
          '${sandbox.readable.length} extra folders',
    );
    await stopKernels(project);
    notifyListeners();
  }

  /// Stops the project's running kernels, so the next run starts a new one
  /// (with the project's current packages and policy). Their variables are
  /// forgotten.
  Future<void> stopKernels(Project project) async {
    for (final open in [..._open.values]) {
      if (open.project.id == project.id && open.kernel.running) {
        await open.shutdownKernel();
      }
    }
  }

  /// Variables the kernel can read to find the project's things.
  Map<String, String> environmentOf(Project project) => {
    'MLSTUDIO_PROJECT': project.rootPath,
    'MLSTUDIO_MODELS': p.join(project.rootPath, 'models'),
    'MLSTUDIO_RUNS': p.join(project.rootPath, 'runs'),
  };

  @override
  void dispose() {
    for (final controller in _open.values) {
      controller.dispose();
    }
    _open.clear();
    super.dispose();
  }
}
