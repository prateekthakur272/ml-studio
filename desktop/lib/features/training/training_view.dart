import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/charts.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'training_controller.dart';
import 'training_dialog.dart';

/// The colour and words for a run's status.
(String, Color) trainingStatusLook(Pal p, String status) => switch (status) {
  'running' => ('Training', p.accent),
  'completed' => ('Completed', p.ok),
  'failed' => ('Failed', p.err),
  'cancelled' => ('Stopped', p.warn),
  _ => ('Interrupted', p.warn),
};

String _percent(Object? v) =>
    v is num ? '${(v * 100).toStringAsFixed(1)}%' : '–';

String _number(Object? v, [int digits = 4]) =>
    v is num ? v.toStringAsFixed(digits) : '–';

String _duration(num seconds) {
  final s = seconds.round();
  if (s < 90) return '${s}s';
  if (s < 5400) return '${(s / 60).round()} min';
  return '${(s / 3600).toStringAsFixed(1)} h';
}

/// A run's tab: live progress, curves, the epochs, and what came out.
class TrainingView extends StatelessWidget {
  const TrainingView({
    super.key,
    required this.training,
    required this.runId,
    required this.project,
    this.onOpenModel,
  });

  final TrainingController training;
  final String runId;
  final Project project;

  /// Opens the model this run added, by its file name.
  final void Function(String modelName)? onOpenModel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: training,
    builder: (context, _) {
      final run = training.entry(runId);
      if (run == null) {
        return const Center(child: T('This run no longer exists.', size: 13));
      }
      final state = training.live[run.id];
      return FutureBuilder<List<Map<String, Object?>>>(
        // Re-read when a row arrives; a finished run reads its file once.
        key: ValueKey('${run.id}-${run.status}-${state?.metrics.length}'),
        future: training.metricsOf(run),
        builder: (context, snapshot) => _Body(
          training: training,
          run: run,
          state: state,
          rows: snapshot.data ?? const [],
          project: project,
          onOpenModel: onOpenModel,
        ),
      );
    },
  );
}

class _Body extends StatelessWidget {
  const _Body({
    required this.training,
    required this.run,
    required this.state,
    required this.rows,
    required this.project,
    required this.onOpenModel,
  });

  final TrainingController training;
  final TrainingRun run;
  final LiveTraining? state;
  final List<Map<String, Object?>> rows;
  final Project project;
  final void Function(String modelName)? onOpenModel;

  Widget _card(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          T(title, size: 12.5, weight: FontWeight.w600),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  List<List<double>> _series(String key) => [
    for (final row in rows)
      if (row['epoch'] is num && row[key] is num)
        [(row['epoch'] as num).toDouble(), (row[key] as num).toDouble()],
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (statusText, statusColor) = trainingStatusLook(p, run.status);
    final running = run.status == 'running';
    final last = rows.isEmpty ? null : rows.last;
    final done = (last?['epoch'] as num?)?.toInt() ?? 0;
    Map<String, Object?>? best;
    for (final row in rows) {
      if (row['val_acc'] is num &&
          (best == null ||
              (row['val_acc'] as num) > (best['val_acc'] as num))) {
        best = row;
      }
    }
    final seconds = rows.fold<num>(
      0,
      (sum, row) => sum + ((row['seconds'] as num?) ?? 0),
    );
    final remaining = running && done > 0
        ? (seconds / done) * (run.epochs - done)
        : null;
    final settings = TrainingController.settingsOf(run);
    final epochsAxis = (1.0, math.max(2.0, run.epochs.toDouble()));
    final lossTop = [
      for (final key in ['train_loss', 'val_loss'])
        for (final point in _series(key)) point[1],
    ].fold<double>(0.1, math.max);

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Row(
            children: [
              Expanded(child: T(run.name, size: 15, weight: FontWeight.w700)),
              StatusPill(label: statusText, color: statusColor, dot: running),
            ],
          ),
          T(
            '${run.architecture} on ${run.datasetName} · '
            '${run.createdAt.toLocal().toString().substring(0, 16)}',
            size: 12,
            color: p.muted,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (running)
                Btn(
                  key: const ValueKey('train-cancel'),
                  label: 'Stop',
                  outlined: true,
                  onClick: () => training.cancel(run.id),
                ),
              if (run.resumable && settings != null)
                Btn(
                  key: const ValueKey('train-resume'),
                  label: 'Resume',
                  primary: true,
                  onClick: training.backend.ready
                      ? () => training.resume(project, run)
                      : null,
                ),
              if (!running && settings != null)
                Btn(
                  key: const ValueKey('train-repeat'),
                  label: 'Repeat with changes…',
                  outlined: true,
                  onClick: training.backend.ready
                      ? () => showDialog<void>(
                          context: context,
                          builder: (context) => TrainingDialog(
                            project: project,
                            training: training,
                            initialDatasetId: run.datasetId,
                            initial: settings,
                          ),
                        )
                      : null,
                ),
            ],
          ),
          if (running) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                key: const ValueKey('train-progress'),
                value: (state?.progress ?? 0).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: p.border,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 4),
            T(
              [
                'epoch ${math.min(done + 1, run.epochs)} of ${run.epochs}',
                '${((state?.progress ?? 0) * 100).round()}%',
                if (remaining != null) 'about ${_duration(remaining)} left',
              ].join(' · '),
              size: 11.5,
              color: p.muted,
            ),
          ],
          if (run.error case final error?) ...[
            const SizedBox(height: 10),
            NoteBox(error, kind: NoteKind.warning),
          ],
          if (run.status == 'completed' && run.modelName != null) ...[
            const SizedBox(height: 10),
            PanelCard(
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: p.ok, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: T(
                      'Added ${run.modelName} to the project. Best validation '
                      'accuracy ${_percent(run.bestValAcc)} at epoch '
                      '${run.bestEpoch ?? '–'}.',
                      size: 12.5,
                      maxLines: 3,
                    ),
                  ),
                  if (onOpenModel != null)
                    Btn(
                      key: const ValueKey('train-open-model'),
                      label: 'Open model',
                      outlined: true,
                      onClick: () => onOpenModel!(run.modelName!),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (last != null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in [
                  ('Best validation accuracy', _percent(best?['val_acc'])),
                  ('Last validation accuracy', _percent(last['val_acc'])),
                  ('Last training accuracy', _percent(last['train_acc'])),
                  ('Last validation loss', _number(last['val_loss'])),
                  ('Last training loss', _number(last['train_loss'])),
                  ('Time so far', _duration(seconds)),
                ])
                  SizedBox(
                    width: 150,
                    child: PanelCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          T(label, size: 11, color: p.muted),
                          MonoText(value, size: 17),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            T(
              running
                  ? 'Waiting for the first epoch…'
                  : 'No epoch was finished in this run.',
              size: 12,
              color: p.muted,
            )
          else ...[
            _card(
              'Loss',
              LineChart(
                series: [
                  ('train', _series('train_loss')),
                  ('validation', _series('val_loss')),
                ],
                xLabel: 'epoch',
                yLabel: 'loss',
                xRange: epochsAxis,
                yRange: (0, lossTop * 1.05),
              ),
            ),
            _card(
              'Accuracy',
              LineChart(
                series: [
                  ('train', _series('train_acc')),
                  ('validation', _series('val_acc')),
                ],
                xLabel: 'epoch',
                yLabel: 'accuracy',
                xRange: epochsAxis,
              ),
            ),
            _card(
              'Epochs',
              Column(
                children: [
                  for (final (i, row) in [
                    const <String, Object?>{},
                    ...rows,
                  ].indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          for (final (j, text)
                              in (i == 0
                                      ? [
                                          'epoch',
                                          'train loss',
                                          'train acc',
                                          'val loss',
                                          'val acc',
                                          'time',
                                        ]
                                      : [
                                          '${row['epoch']}',
                                          _number(row['train_loss']),
                                          _percent(row['train_acc']),
                                          _number(row['val_loss']),
                                          _percent(row['val_acc']),
                                          _duration(
                                            (row['seconds'] as num?) ?? 0,
                                          ),
                                        ])
                                  .indexed)
                            Expanded(
                              flex: j == 0 ? 1 : 2,
                              child: T(
                                text,
                                size: 11.5,
                                color: i == 0 ? p.muted : p.text,
                                maxLines: 1,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (state != null && state!.log.isNotEmpty)
            _card(
              'Log',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in state!.log)
                    T(line, size: 11.5, color: p.muted, maxLines: 3),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
