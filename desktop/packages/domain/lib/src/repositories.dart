import 'app_error.dart';
import 'entities.dart';
import 'task.dart';

abstract interface class ProjectRepository {
  Future<Project> create({required String name, required String rootPath});

  /// Most recently opened first.
  Future<List<Project>> list();

  /// Adds a project that already has a folder with a manifest, such as one the
  /// database lost. Keeps the manifest's id and name when it can. Throws
  /// [AppError] if the folder has no readable manifest.
  Future<Project> register(String rootPath);

  /// Loads the project and marks it as recently used.
  Future<Project> open(String id);

  /// Gives the project another name, of 1 to 120 characters. Only the name
  /// changes: the folder keeps its own. Throws [AppError] for a bad name.
  Future<Project> rename(String id, String name);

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
  Future<void> remove(String projectId, String artifactId);

  /// Changes the name the artifact is shown under. The file is not touched.
  Future<void> rename(String projectId, String artifactId, String displayName);
}

abstract interface class DatasetRepository {
  /// Adds or updates. Throws [AppError] if the project already has the path.
  Future<void> save(Dataset dataset);

  /// Oldest first.
  Future<List<Dataset>> list(String projectId);

  /// Removes the reference. Never deletes files on disk.
  Future<void> remove(String projectId, String datasetId);
}

abstract interface class TrainingRepository {
  Future<void> save(TrainingRun run);

  /// Newest first.
  Future<List<TrainingRun>> list(String projectId);

  Future<void> remove(String projectId, String runId);
}

abstract interface class EvaluationRepository {
  Future<void> save(EvaluationRun run);

  /// Newest first.
  Future<List<EvaluationRun>> list(String projectId);

  Future<void> remove(String projectId, String runId);
}

abstract interface class TaskRepository {
  Future<void> save(TaskRecord task);

  /// Of one project, or of the app when [projectId] is null.
  Future<List<TaskRecord>> recent({String? projectId, int limit = 50});

  /// Marks every unfinished task of the project (or of the app) as
  /// interrupted. Called when they are first loaded.
  Future<int> interruptUnfinished({String? projectId});
}
