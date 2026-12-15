import 'dart:async';

import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/sqlite_repositories.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

class MemoryProjects implements ProjectRepository {
  final items = <Project>[];

  @override
  Future<Project> create({
    required String name,
    required String rootPath,
  }) async {
    if (name.trim().isEmpty) {
      throw AppError(
        ErrorCode.invalidRequest,
        'Enter a project name.',
        component: 'projects',
      );
    }
    final resolvedPath = p.join(
      rootPath,
      SqliteProjectRepository.sanitizeSubfolderName(name),
    );
    final now = DateTime.utc(2026);
    final project = Project(
      id: 'p${items.length}',
      name: name.trim(),
      rootPath: resolvedPath,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    );
    items.add(project);
    return project;
  }

  @override
  Future<List<Project>> list() async => List.of(items);

  @override
  Future<Project> open(String id) async => items.firstWhere((p) => p.id == id);

  @override
  Future<void> delete(String id) async => items.removeWhere((p) => p.id == id);
}

class MemoryTasks implements TaskRepository {
  final saved = <String, TaskRecord>{};
  final history = <TaskStatus>[];

  @override
  Future<void> save(TaskRecord task) async {
    saved[task.id] = task;
    history.add(task.status);
  }

  @override
  Future<List<TaskRecord>> recent({int limit = 50}) async =>
      saved.values.toList();

  @override
  Future<int> interruptUnfinished() async => 0;
}

LogStore quietLog() => LogStore();

class MemoryArtifacts implements ArtifactRepository {
  final items = <(Artifact, ModelRecord)>[];

  @override
  Future<void> add(Artifact artifact, ModelRecord model) async =>
      items.add((artifact, model));

  @override
  Future<List<(Artifact, ModelRecord)>> list(String projectId) async => [
    for (final item in items)
      if (item.$1.projectId == projectId) item,
  ];

  @override
  Future<void> remove(String artifactId) async =>
      items.removeWhere((i) => i.$1.id == artifactId);
}
