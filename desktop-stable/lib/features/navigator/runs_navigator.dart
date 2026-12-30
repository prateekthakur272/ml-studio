import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../evaluations/evaluations_controller.dart';
import '../training/training_controller.dart';
import '../workflows/workflow_models.dart';
import '../workflows/workflows_controller.dart';

/// Everything the project has run, newest first, whatever kind: a training, an evaluation, a workflow. A row opens its
/// own panel.
class RunsNavigator extends StatelessWidget {
  const RunsNavigator({
    super.key,
    required this.project,
    this.training,
    this.evaluations,
    this.workflows,
    this.onOpenTraining,
    this.onOpenEvaluation,
    this.onOpenWorkflow,
    this.about,
    this.emptyNote,
  });

  /// Only the runs that mention this (a model, a dataset or a workflow name); all of them when null.
  final String? about;

  /// Said when there are none; the usual note when null.
  final String? emptyNote;

  final Project project;
  final TrainingController? training;
  final EvaluationsController? evaluations;
  final WorkflowsController? workflows;
  final ValueChanged<TrainingRun>? onOpenTraining;
  final ValueChanged<EvaluationRun>? onOpenEvaluation;
  final ValueChanged<String>? onOpenWorkflow;

  List<_Row> _rows() {
    final id = project.id;
    final rows = <_Row>[
      for (final r in training?.runsOf(id) ?? const <TrainingRun>[])
        _Row(
          when: r.createdAt,
          status: r.status,
          icon: Icons.model_training_rounded,
          title: r.name,
          detail: r.bestValAcc == null
              ? 'training on ${r.datasetName}'
              : 'training on ${r.datasetName}  ·  ${(r.bestValAcc! * 100).toStringAsFixed(1)}%',
          open: () => onOpenTraining?.call(r),
          key: 'run-train-${r.id}',
        ),
      for (final r in evaluations?.runsOf(id) ?? const <EvaluationRun>[])
        _Row(
          when: r.createdAt,
          status: r.status,
          icon: Icons.bar_chart_rounded,
          title: '${r.modelName} on ${r.datasetName}',
          detail: 'evaluation',
          open: r.status == 'completed'
              ? () => onOpenEvaluation?.call(r)
              : null,
          key: 'run-eval-${r.id}',
        ),
      for (final w in workflows?.workflowsOf(id) ?? const <WorkflowDef>[])
        for (final r in workflows!.runsOf(id, w.name))
          _Row(
            when: r.createdAt,
            status: r.status,
            icon: Icons.account_tree_outlined,
            title: w.name,
            detail:
                'workflow  ·  ${r.steps.where((s) => s.status == 'completed').length} of ${r.steps.length} steps',
            open: () => onOpenWorkflow?.call(w.name),
            key: 'run-workflow-${r.id}',
          ),
    ];
    rows.sort((a, b) => b.when.compareTo(a.when));
    final about = this.about?.toLowerCase();
    if (about == null || about.isEmpty) return rows;
    return [
      for (final r in rows)
        if ('${r.title} ${r.detail}'.toLowerCase().contains(about)) r,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rows = _rows();
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: T(
          emptyNote ?? 'Nothing has been run in this project yet. Trainings, evaluations and workflows appear here as they run.',
          size: 12,
          color: p.muted,
          maxLines: 5,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [for (final r in rows) r.build(context)],
    );
  }
}

class _Row {
  const _Row({
    required this.when,
    required this.status,
    required this.icon,
    required this.title,
    required this.detail,
    required this.open,
    required this.key,
  });

  final DateTime when;
  final String status;
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? open;
  final String key;

  Widget build(BuildContext context) {
    final p = context.pal;
    final color = switch (status) {
      'completed' => p.ok,
      'running' => p.accent,
      'failed' => p.err,
      _ => p.warn,
    };
    final mark = switch (status) {
      'completed' => Icons.check_circle_outline_rounded,
      'running' => Icons.sync_rounded,
      'failed' => Icons.error_outline_rounded,
      _ => Icons.remove_circle_outline_rounded,
    };
    return HoverBuilder(
      key: ValueKey(key),
      cursor: open == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onTap: open,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        color: hovered && open != null ? p.hover.withValues(alpha: 0.7) : null,
        child: Row(
          children: [
            Icon(mark, size: 15, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(title, size: 12.5, weight: FontWeight.w600, maxLines: 1),
                  T(
                    '$detail  ·  ${_ago(when)}',
                    size: 11,
                    color: p.muted,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            Icon(icon, size: 12, color: p.muted),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime when) {
    final d = DateTime.now().difference(when);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }
}
