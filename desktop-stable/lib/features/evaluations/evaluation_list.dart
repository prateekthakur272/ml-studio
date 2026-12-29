import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'evaluation_dialog.dart';
import 'evaluations_controller.dart';

/// The number that sums a run up, as text.
String headline(EvaluationRun run) {
  if (run.metricsJson == null) return '';
  final metrics = jsonDecode(run.metricsJson!) as Map<String, dynamic>;
  final (label, key) = switch (run.task) {
    'detection' => ('mAP@0.5', 'map50'),
    'regression' => ('MAE', 'mae'),
    _ => ('accuracy', 'accuracy'),
  };
  final value = metrics[key] as num?;
  if (value == null) return '';
  return run.task == 'regression'
      ? '$label ${value.toStringAsPrecision(4)}'
      : '$label ${(value * 100).toStringAsFixed(1)}%';
}

/// The project's evaluation runs, on the overview.
class EvaluationList extends StatelessWidget {
  const EvaluationList({
    super.key,
    required this.project,
    required this.evaluations,
    required this.onOpen,
    required this.onCompare,
    required this.onRemoved,
  });

  final Project project;
  final EvaluationsController evaluations;
  final void Function(EvaluationRun) onOpen;
  final void Function(List<String> runIds) onCompare;
  final void Function(String runId) onRemoved;

  Future<void> _remove(BuildContext context, EvaluationRun run) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Delete this run?',
        width: 420,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Keep', onClick: () => Navigator.pop(context, false)),
          Btn(
            label: 'Delete run',
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: const T(
          'Its scores and result file are deleted. The model and dataset are '
          'not touched.',
          size: 12.5,
          maxLines: 4,
        ),
      ),
    );
    if (sure != true) return;
    onRemoved(run.id);
    await evaluations.remove(run);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: evaluations,
    builder: (context, _) {
      final p = context.pal;
      final runs = evaluations.runsOf(project.id) ?? const <EvaluationRun>[];
      final chosen = [
        for (final run in runs)
          if (evaluations.compared.contains(run.id)) run.id,
      ];
      return PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const T('Evaluations', size: 14, weight: FontWeight.w700),
                    const SizedBox(width: 8),
                    T('${runs.length}', size: 12, color: p.muted),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (chosen.length > 1)
                      Btn(
                        label: 'Compare ${chosen.length}',
                        outlined: true,
                        onClick: () => onCompare(chosen),
                      ),
                    Btn(
                      label: 'New evaluation',
                      outlined: true,
                      onClick: evaluations.backend.ready
                          ? () => showDialog<void>(
                              context: context,
                              builder: (context) => EvaluationDialog(
                                project: project,
                                evaluations: evaluations,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ],
            ),
            if (runs.where((r) => r.status == 'completed').length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: T(
                  'Tick two or more runs to compare their scores.',
                  size: 11.5,
                  color: p.muted,
                ),
              ),
            const SizedBox(height: 8),
            if (runs.isEmpty)
              T(
                'No runs yet. An evaluation scores an ONNX model on a dataset.',
                size: 12,
                color: p.muted,
              ),
            for (final run in runs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Checkbox(
                      key: ValueKey('compare-${run.id}'),
                      activeColor: p.accent,
                      side: BorderSide(color: p.muted, width: 1.5),
                      visualDensity: VisualDensity.compact,
                      value: evaluations.compared.contains(run.id),
                      onChanged: run.status == 'completed'
                          ? (_) => evaluations.toggleCompare(run.id)
                          : null,
                    ),
                    Expanded(
                      child: InkWell(
                        key: ValueKey('run-${run.id}'),
                        onTap: run.status == 'completed'
                            ? () => onOpen(run)
                            : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            T(
                              '${run.modelName} on ${run.datasetName}',
                              size: 13,
                              weight: FontWeight.w600,
                            ),
                            T(
                              [
                                run.split.isEmpty ? 'all samples' : run.split,
                                if (run.status == 'completed')
                                  headline(run)
                                else if (run.status == 'running')
                                  'running '
                                      '${((evaluations.progress[run.id] ?? 0) * 100).round()}%'
                                else
                                  run.status,
                                run.createdAt.toLocal().toString().substring(
                                  0,
                                  16,
                                ),
                              ].join(' · '),
                              size: 11.5,
                              color: p.muted,
                            ),
                            if (run.error case final error?)
                              T(error, size: 11.5, color: p.warn, maxLines: 4),
                          ],
                        ),
                      ),
                    ),
                    if (run.status == 'running')
                      Btn(
                        label: 'Cancel',
                        outlined: true,
                        onClick: () => evaluations.cancel(run.id),
                      )
                    else
                      IconButton(
                        tooltip: 'Delete run',
                        iconSize: 16,
                        icon: Icon(Icons.close_rounded, color: p.muted),
                        onPressed: () => _remove(context, run),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
