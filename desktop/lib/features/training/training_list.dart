import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'training_controller.dart';
import 'training_dialog.dart';
import 'training_view.dart';

/// The project's training runs, on the overview.
class TrainingList extends StatelessWidget {
  const TrainingList({
    super.key,
    required this.project,
    required this.training,
    required this.onOpen,
    required this.onRemoved,
  });

  final Project project;
  final TrainingController training;
  final void Function(TrainingRun) onOpen;
  final void Function(String runId) onRemoved;

  Future<void> _remove(BuildContext context, TrainingRun run) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Delete this training run?',
        width: 440,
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
          'Its curves and checkpoints are deleted, so it can no longer be '
          'resumed. The model it added to the project stays.',
          size: 12.5,
          maxLines: 4,
        ),
      ),
    );
    if (sure != true) return;
    onRemoved(run.id);
    await training.remove(run);
  }

  String _line(Pal p, TrainingRun run) {
    final live = training.live[run.id];
    return [
      run.architecture,
      run.datasetName,
      if (run.status == 'running')
        'training ${((live?.progress ?? 0) * 100).round()}%'
      else if (run.bestValAcc != null)
        'best ${(run.bestValAcc! * 100).toStringAsFixed(1)}%'
      else
        trainingStatusLook(p, run.status).$1.toLowerCase(),
      run.createdAt.toLocal().toString().substring(0, 16),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: training,
    builder: (context, _) {
      final p = context.pal;
      final runs = training.runsOf(project.id) ?? const <TrainingRun>[];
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
                    const T('Training', size: 14, weight: FontWeight.w700),
                    const SizedBox(width: 8),
                    T('${runs.length}', size: 12, color: p.muted),
                  ],
                ),
                Btn(
                  key: const ValueKey('training-new'),
                  label: 'New training run',
                  outlined: true,
                  onClick: training.backend.ready
                      ? () => showDialog<void>(
                          context: context,
                          builder: (context) => TrainingDialog(
                            project: project,
                            training: training,
                          ),
                        )
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (runs.isEmpty)
              T(
                'No runs yet. Training teaches an image classifier from a '
                'dataset and adds the result to the project as a model.',
                size: 12,
                color: p.muted,
                maxLines: 3,
              ),
            for (final run in runs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        key: ValueKey('train-run-${run.id}'),
                        onTap: () => onOpen(run),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            T(run.name, size: 13, weight: FontWeight.w600),
                            T(_line(p, run), size: 11.5, color: p.muted),
                            if (run.error case final error?)
                              T(error, size: 11.5, color: p.warn, maxLines: 3),
                          ],
                        ),
                      ),
                    ),
                    if (run.status == 'running')
                      Btn(
                        label: 'Stop',
                        outlined: true,
                        onClick: () => training.cancel(run.id),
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
