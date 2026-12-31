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
  });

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
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rows = _rows();
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: T(
          'Nothing has been run in this project yet. Trainings, evaluations and workflows appear here as they run.',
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
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
        decoration: BoxDecoration(
          color: hovered && open != null ? p.hover : null,
          borderRadius: BorderRadius.circular(kRadiusControl),
        ),
        child: Row(
          children: [
            // The status is the tile: its colour and mark say how the run went.
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(kRadiusControl),
              ),
              child: Icon(mark, size: 16, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: T(
                          title,
                          size: 12.5,
                          weight: FontWeight.w500,
                          maxLines: 1,
                        ),
                      ),
                      const SizedBox(width: 6),
                      T(_ago(when), size: 11, color: p.muted, maxLines: 1),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(icon, size: 12, color: p.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: T(detail, size: 11, color: p.muted, maxLines: 2),
                      ),
                    ],
                  ),
                ],
              ),
            ),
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
