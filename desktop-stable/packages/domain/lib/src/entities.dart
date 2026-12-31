/// A project: a name and a directory chosen by the user.
class Project {
  const Project({
    required this.id,
    required this.name,
    required this.rootPath,
    required this.createdAt,
    required this.updatedAt,
    required this.schemaVersion,
  });

  final String id;
  final String name;
  final String rootPath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schemaVersion;
}

/// A registered model file.
class Artifact {
  const Artifact({
    required this.id,
    required this.projectId,
    required this.displayName,
    required this.uri,
    required this.format,
    required this.artifactKind,
    required this.sizeBytes,
    required this.createdAt,
    required this.availabilityStatus,
    this.checksum,
  });

  final String id;
  final String projectId;
  final String displayName;
  final String uri;
  final String format;
  final String artifactKind;
  final int sizeBytes;
  final String? checksum;
  final DateTime createdAt;
  final String availabilityStatus;
}

/// Model metadata detected when an artifact was imported.
class ModelRecord {
  const ModelRecord({
    required this.id,
    required this.projectId,
    required this.artifactId,
    required this.name,
    required this.supportLevel,
    required this.createdAt,
    this.framework,
    this.frameworkVersion,
    this.warnings = const [],
    this.nodeCount = 0,
  });

  final String id;
  final String projectId;
  final String artifactId;
  final String name;
  final String? framework;
  final String? frameworkVersion;
  final String supportLevel;
  final List<String> warnings;
  final int nodeCount;
  final DateTime createdAt;
}

/// A dataset a project refers to. The files are never copied or changed.
class Dataset {
  const Dataset({
    required this.id,
    required this.projectId,
    required this.name,
    required this.path,
    required this.format,
    required this.task,
    required this.sampleCount,
    required this.classCount,
    required this.fingerprint,
    required this.createdAt,
    this.splitJson,
  });

  final String id;
  final String projectId;
  final String name;
  final String path;
  final String format;
  final String task;
  final int sampleCount;
  final int classCount;

  /// Of the annotations when it was added or last changed here.
  final String fingerprint;

  /// The project's own train/validation/test split, when one was chosen.
  final String? splitJson;
  final DateTime createdAt;

  Dataset copyWith({String? splitJson, bool clearSplit = false}) => Dataset(
    id: id,
    projectId: projectId,
    name: name,
    path: path,
    format: format,
    task: task,
    sampleCount: sampleCount,
    classCount: classCount,
    fingerprint: fingerprint,
    createdAt: createdAt,
    splitJson: clearSplit ? null : splitJson ?? this.splitJson,
  );
}

/// One training of an image classifier. The per-epoch numbers are in
/// `<runDir>/metrics.jsonl`; the settings are kept here so a run can be
/// repeated or resumed.
class TrainingRun {
  const TrainingRun({
    required this.id,
    required this.projectId,
    required this.name,
    required this.architecture,
    required this.datasetId,
    required this.datasetName,
    required this.status,
    required this.runDir,
    required this.configJson,
    required this.epochs,
    required this.createdAt,
    this.bestEpoch,
    this.bestValAcc,
    this.modelName,
    this.error,
  });

  final String id;
  final String projectId;
  final String name;
  final String architecture;

  /// Names are kept, so a run still reads after its dataset is removed.
  final String datasetId;
  final String datasetName;

  /// `running`, `completed`, `failed`, `cancelled` or `interrupted`.
  final String status;
  final String runDir;

  /// The settings the task was started with.
  final String configJson;
  final int epochs;
  final int? bestEpoch;
  final double? bestValAcc;

  /// The model this run added to the project.
  final String? modelName;
  final String? error;
  final DateTime createdAt;

  bool get resumable => status == 'cancelled' || status == 'interrupted';

  /// The same run, kept in [folder]: the host decides it once the run starts.
  TrainingRun inFolder(String folder) => TrainingRun(
    id: id,
    projectId: projectId,
    name: name,
    architecture: architecture,
    datasetId: datasetId,
    datasetName: datasetName,
    status: status,
    runDir: folder,
    configJson: configJson,
    epochs: epochs,
    createdAt: createdAt,
    bestEpoch: bestEpoch,
    bestValAcc: bestValAcc,
    modelName: modelName,
    error: error,
  );

  TrainingRun finished(
    String status, {
    int? bestEpoch,
    double? bestValAcc,
    String? modelName,
    String? error,
  }) => TrainingRun(
    id: id,
    projectId: projectId,
    name: name,
    architecture: architecture,
    datasetId: datasetId,
    datasetName: datasetName,
    status: status,
    runDir: runDir,
    configJson: configJson,
    epochs: epochs,
    createdAt: createdAt,
    bestEpoch: bestEpoch ?? this.bestEpoch,
    bestValAcc: bestValAcc ?? this.bestValAcc,
    modelName: modelName ?? this.modelName,
    error: error ?? this.error,
  );
}

/// One evaluation of a model on a dataset. The full result is a file.
class EvaluationRun {
  const EvaluationRun({
    required this.id,
    required this.projectId,
    required this.modelName,
    required this.datasetId,
    required this.datasetName,
    required this.task,
    required this.split,
    required this.status,
    required this.resultPath,
    required this.createdAt,
    this.metricsJson,
    this.error,
  });

  final String id;
  final String projectId;

  /// Names are kept, so a run still reads after its model or dataset is removed.
  final String modelName;
  final String datasetId;
  final String datasetName;
  final String task;
  final String split;

  /// `running`, `completed`, `failed`, `cancelled` or `interrupted`.
  final String status;
  final String resultPath;
  final String? metricsJson;
  final String? error;
  final DateTime createdAt;

  EvaluationRun finished(String status, {String? metricsJson, String? error}) =>
      EvaluationRun(
        id: id,
        projectId: projectId,
        modelName: modelName,
        datasetId: datasetId,
        datasetName: datasetName,
        task: task,
        split: split,
        status: status,
        resultPath: resultPath,
        createdAt: createdAt,
        metricsJson: metricsJson ?? this.metricsJson,
        error: error ?? this.error,
      );
}
