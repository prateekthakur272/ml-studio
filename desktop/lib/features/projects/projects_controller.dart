import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../core/log.dart';

const settingsTab = 'settings';

/// Project list and the open tabs of the work area.
class ProjectsController extends ChangeNotifier {
  ProjectsController(this._repository, this._log);

  final ProjectRepository _repository;
  final LogStore _log;

  List<Project> projects = const [];
  bool loading = true;
  AppError? error;

  /// Project ids, plus [settingsTab].
  final List<String> openTabs = [];
  String? activeTab;

  Project? project(String? id) {
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  Project? get activeProject => project(activeTab);

  Future<void> load() => _run(() async {
    projects = await _repository.list();
    loading = false;
  });

  Future<bool> create(String name, String rootPath) => _run(() async {
    final created = await _repository.create(name: name, rootPath: rootPath);
    projects = await _repository.list();
    show(created.id);
  });

  /// Adds a project folder the database does not know, then opens it.
  Future<bool> register(String rootPath) => _run(() async {
    final project = await _repository.register(rootPath);
    projects = await _repository.list();
    show(project.id);
  });

  Future<bool> open(String id) => _run(() async {
    await _repository.open(id);
    projects = await _repository.list();
    show(id);
  });

  /// Renames the project. Returns what is wrong with the name, in words, or
  /// null when it worked.
  Future<String?> rename(String id, String name) async {
    try {
      await _repository.rename(id, name);
      projects = await _repository.list();
      _log.record('info', 'projects', 'PROJECT_RENAMED', name.trim());
      notifyListeners();
      return null;
    } on AppError catch (failure) {
      return failure.message;
    }
  }

  /// Removes metadata only; files on disk are untouched.
  Future<bool> delete(String id) => _run(() async {
    await _repository.delete(id);
    projects = await _repository.list();
    close(id);
  });

  /// Returns to the start screen without deleting the project.
  void closeActive() {
    openTabs.clear();
    activeTab = null;
    notifyListeners();
  }

  void show(String tab) {
    if (!openTabs.contains(tab)) openTabs.add(tab);
    activeTab = tab;
    notifyListeners();
  }

  void close(String tab) {
    final index = openTabs.indexOf(tab);
    if (index < 0) return;
    openTabs.removeAt(index);
    if (activeTab == tab) {
      activeTab = openTabs.isEmpty
          ? null
          : openTabs[index.clamp(0, openTabs.length - 1)];
    }
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  Future<bool> _run(Future<void> Function() action) async {
    error = null;
    var succeeded = false;
    try {
      await action();
      succeeded = true;
    } on AppError catch (failure) {
      error = failure;
    } on Exception catch (failure) {
      error = AppError(
        ErrorCode.internalError,
        'The project database could not be accessed.',
        component: 'projects',
        details: '$failure',
      );
    }
    if (error != null) {
      loading = false;
      _log.record(
        'error',
        error!.component,
        error!.code.wireName,
        '${error!.diagnosticId} ${error!.details ?? error!.message}',
      );
    }
    notifyListeners();
    return succeeded;
  }
}
