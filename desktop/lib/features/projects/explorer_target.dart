import 'package:ml_studio_domain/ml_studio_domain.dart';

/// What a row of the side pane stands for, so the owner of the controllers can
/// say what the right-click menu offers.
sealed class ExplorerTarget {
  const ExplorerTarget();
}

class ProjectTarget extends ExplorerTarget {
  const ProjectTarget();
}

class OverviewTarget extends ExplorerTarget {
  const OverviewTarget();
}

/// A folder row of the project view: `models`, `datasets`, `training`,
/// `evaluations` or `notebooks`.
class GroupTarget extends ExplorerTarget {
  const GroupTarget(this.kind);
  final String kind;
}

class ModelTarget extends ExplorerTarget {
  const ModelTarget(this.artifact);
  final Artifact artifact;
}

class DatasetTarget extends ExplorerTarget {
  const DatasetTarget(this.dataset);
  final Dataset dataset;
}

class TrainingTarget extends ExplorerTarget {
  const TrainingTarget(this.run);
  final TrainingRun run;
}

class EvaluationTarget extends ExplorerTarget {
  const EvaluationTarget(this.run);
  final EvaluationRun run;
}

class NotebookTarget extends ExplorerTarget {
  const NotebookTarget(this.path);
  final String path;
}

/// A file or folder of the project's own file view.
class FileTarget extends ExplorerTarget {
  const FileTarget(this.path, {required this.isDirectory});
  final String path;
  final bool isDirectory;
}
