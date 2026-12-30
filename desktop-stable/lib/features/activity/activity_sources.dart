import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart'
    show WorkerManager, WorkerState;

import '../evaluations/evaluations_controller.dart';
import '../models/models_controller.dart';
import '../packages/env_activity.dart';
import '../tasks/tasks_controller.dart';
import '../training/training_controller.dart';
import '../workflows/workflows_controller.dart';
import 'activity_viewer.dart';

/// Everything the app is doing for one project, read from the controllers that do it, in the order a person would look:
/// the newest kind of work first. Nothing here keeps state: the viewer asks again whenever any of them changes.
class ActivitySources {
  const ActivitySources({
    required this.project,
    required this.models,
    required this.tasks,
    required this.env,
    this.training,
    this.evaluations,
    this.workflows,
  });

  final Project project;
  final ModelsController models;
  final TasksController tasks;
  final EnvActivity env;
  final TrainingController? training;
  final EvaluationsController? evaluations;
  final WorkflowsController? workflows;

  WorkerManager get _worker => tasks.worker;

  /// Tells the viewer when to ask again.
  Listenable get changes => Listenable.merge([
    models,
    tasks,
    env,
    ?training,
    ?evaluations,
    ?workflows,
  ]);

  List<Activity> current() {
    final id = project.id;
    final found = <Activity>[];

    for (final run in workflows?.runningOf(id) ?? const []) {
      final done = run.steps.where((s) => s.status == 'completed').length;
      final now = run.steps
          .where((s) => s.status == 'running')
          .map((s) => s.id);
      found.add(
        Activity(
          id: 'workflow-${run.id}',
          title: 'Workflow ${run.workflowName}',
          detail: now.isEmpty
              ? '$done of ${run.steps.length} steps'
              : '${now.first}  ·  $done of ${run.steps.length} steps',
          progress: run.steps.isEmpty ? null : done / run.steps.length,
          icon: Icons.account_tree_outlined,
          onCancel: () => workflows!.cancel(id, run.id),
        ),
      );
    }

    final trainingRuns = training?.runsOf(id) ?? const <TrainingRun>[];
    for (final run in trainingRuns) {
      final live = training!.live[run.id];
      if (live == null) continue;
      final epoch = live.metrics.isEmpty ? null : live.metrics.last['epoch'];
      final epochs = live.metrics.isEmpty ? null : live.metrics.last['epochs'];
      found.add(
        Activity(
          id: 'training-${run.id}',
          title: 'Training ${run.name}',
          detail: epoch == null ? null : 'epoch $epoch of $epochs',
          progress: live.progress,
          icon: Icons.model_training_rounded,
          onCancel: () => training!.cancel(run.id),
        ),
      );
    }

    final evaluationRuns = evaluations?.runsOf(id) ?? const <EvaluationRun>[];
    for (final run in evaluationRuns) {
      final value = evaluations!.progress[run.id];
      if (value == null) continue;
      found.add(
        Activity(
          id: 'evaluation-${run.id}',
          title: 'Evaluating ${run.modelName}',
          detail: 'on ${run.datasetName}',
          progress: value,
          icon: Icons.bar_chart_rounded,
          onCancel: () => evaluations!.cancel(run.id),
        ),
      );
    }

    for (final task in tasks.tasks) {
      if (task.projectId != id || task.status.isTerminal) continue;
      found.add(
        Activity(
          id: 'task-${task.id}',
          title: _taskTitle(task.taskType),
          progress: task.progress > 0 ? task.progress : null,
          icon: Icons.hourglass_bottom_rounded,
          onCancel: () => tasks.cancel(task.id),
        ),
      );
    }

    if (models.importing.contains(id)) {
      found.add(
        const Activity(
          id: 'import',
          title: 'Importing a model',
          icon: Icons.file_open_outlined,
        ),
      );
    }

    final line = env.lineOf(id);
    if (line != null) {
      found.add(
        Activity(
          id: 'environment',
          title: 'Setting up Python',
          detail: line.isEmpty ? null : line,
          icon: Icons.inventory_2_outlined,
        ),
      );
    }

    if (_worker.state == WorkerState.starting) {
      found.add(
        const Activity(
          id: 'runtime',
          title: 'Starting the Python runtime',
          icon: Icons.memory_rounded,
        ),
      );
    }
    return found;
  }

  static String _taskTitle(String type) => switch (type) {
    'diagnostics.self_test' => 'Running the self-test',
    final t when t.startsWith('convert') => 'Converting a model',
    final t when t.startsWith('load') => 'Loading a model file',
    _ => 'Working',
  };
}
