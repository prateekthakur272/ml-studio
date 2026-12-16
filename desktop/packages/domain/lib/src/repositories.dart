import 'app_error.dart';
import 'entities.dart';
import 'task.dart';

abstract interface class ProjectRepository {
  Future<Project> create({required String name, required String rootPath});

  /// Most recently opened first.
  Future<List<Project>> list();

  /// Loads the project and marks it as recently used.
  Future<Project> open(String id);

  /// Removes project metadata. Never deletes files on disk.
  Future<void> delete(String id);
}

abstract interface class ArtifactRepository {
  /// Registers an artifact and its model together. Throws [AppError] if the
  /// project already references the same file.
  Future<void> add(Artifact artifact, ModelRecord model);

  /// Oldest first, with availability checked against the file system.
  Future<List<(Artifact, ModelRecord)>> list(String projectId);

  /// Removes the reference. Never deletes files on disk.
  Future<void> remove(String artifactId);
}

abstract interface class TaskRepository {
  Future<void> save(TaskRecord task);
  Future<List<TaskRecord>> recent({int limit = 50});

  /// Marks every unfinished task as interrupted. Called at startup.
  Future<int> interruptUnfinished();
}
