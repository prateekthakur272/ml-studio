import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/charts.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../datasets/datasets_controller.dart';
import '../playground/detection_view.dart';
import '../playground/playground_widgets.dart';
import 'evaluations_controller.dart';

typedef _Json = Map<String, dynamic>;

const _metricNames = {
  'accuracy': 'Accuracy',
  'top5_accuracy': 'Top-5 accuracy',
  'precision': 'Precision',
  'recall': 'Recall',
  'f1': 'F1',
  'weighted_f1': 'Weighted F1',
  'calibration_error': 'Calibration error',
  'map': 'mAP@0.5:0.95',
  'map50': 'mAP@0.5',
  'map75': 'mAP@0.75',
  'best_confidence': 'Best F1 confidence',
  'mae': 'MAE',
  'mse': 'MSE',
  'rmse': 'RMSE',
  'r2': 'R²',
};

/// Scores that are shares are shown as percentages.
String formatMetric(String key, Object? value) {
  if (value is! num) return '–';
  const plain = {'best_confidence', 'mae', 'mse', 'rmse', 'r2'};
  return plain.contains(key)
      ? value.toStringAsPrecision(4)
      : '${(value * 100).toStringAsFixed(1)}%';
}

List<_Json> _objects(Object? v) => (v as List? ?? const []).cast<_Json>();

List<List<double>> _points(Object? v) => [
  for (final point in v as List? ?? const [])
    [(point[0] as num).toDouble(), (point[1] as num).toDouble()],
];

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

/// A table of text cells; the first column is wider.
Widget _table(Pal p, List<String> headings, List<List<String>> rows) => Column(
  children: [
    for (final (i, row) in [headings, ...rows].indexed)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            for (final (j, text) in row.indexed)
              Expanded(
                flex: j == 0 ? 3 : 2,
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
);

/// The tab of one completed run.
class EvaluationView extends StatefulWidget {
  const EvaluationView({
    super.key,
    required this.evaluations,
    required this.run,
  });

  final EvaluationsController evaluations;
  final EvaluationRun run;

  @override
  State<EvaluationView> createState() => _EvaluationViewState();
}

class _EvaluationViewState extends State<EvaluationView> {
  static const _sections = ['Summary', 'Charts', 'Samples'];
  static const _shown = 60;
  String _section = 'Summary';

  @override
  Widget build(BuildContext context) => FutureBuilder<_Json>(
    future: widget.evaluations.result(widget.run),
    builder: (context, snapshot) {
      final p = context.pal;
      final result = snapshot.data;
      if (snapshot.hasError) {
        return const Center(
          child: T('The result file of this run could not be read.', size: 13),
        );
      }
      if (result == null) {
        return Center(child: T('Reading…', size: 12.5, color: p.muted));
      }
      final run = widget.run;
      return Container(
        color: p.bg,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            T(
              '${run.modelName} on ${run.datasetName}',
              size: 15,
              weight: FontWeight.w700,
            ),
            T(
              '${result['evaluated']} samples'
              '${result['skipped'] == 0 ? '' : ', ${result['skipped']} skipped'}'
              ' · ${run.split.isEmpty ? 'all splits' : run.split}'
              ' · ${result['duration_s']} s',
              size: 12,
              color: p.muted,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final section in _sections)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Btn(
                      label: section,
                      primary: _section == section,
                      outlined: _section != section,
                      onClick: () => setState(() => _section = section),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: switch (_section) {
                'Summary' => _summary(context, result),
                'Charts' => _charts(result),
                _ => _samples(context, result),
              },
            ),
          ],
        ),
      );
    },
  );

  Widget _summary(BuildContext context, _Json result) {
    final p = context.pal;
    final detection = result['task'] == 'detection';
    final classes = _objects(result['classes']);
    final columns = [
      'support',
      'precision',
      'recall',
      'f1',
      if (detection) 'ap50',
      'ap',
    ];
    return ListView(
      children: [
        for (final note in result['notes'] as List? ?? const [])
          NoteBox('$note'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in (result['metrics'] as _Json).entries)
              SizedBox(
                width: 150,
                child: PanelCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T(_metricNames[e.key] ?? e.key, size: 11, color: p.muted),
                      MonoText(formatMetric(e.key, e.value), size: 17),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (classes.isNotEmpty)
          _card(
            'Per class',
            _table(
              p,
              ['class', ...columns.map((c) => c.toUpperCase())],
              [
                for (final row in classes)
                  [
                    '${row['name']}',
                    for (final c in columns)
                      c == 'support' ? '${row[c]}' : formatMetric(c, row[c]),
                  ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _charts(_Json result) {
    final confusion = result['confusion'] as _Json?;
    final curves = _objects(result['pr_curves']);
    final confidence = result['confidence'] as _Json?;
    final byConfidence = result['by_confidence'] as List?;
    final calibration = result['calibration'] as List?;
    final residuals = result['residuals'] as _Json?;
    final scatter = result['scatter'] == null
        ? null
        : _points(result['scatter']);
    // With many classes, the lines of the eight with the most samples.
    final support = {
      for (final c in _objects(result['classes'])) c['name']: c['support'],
    };
    curves.sort(
      (a, b) => ((support[b['name']] ?? 0) as int).compareTo(
        (support[a['name']] ?? 0) as int,
      ),
    );
    double low = 0, high = 1;
    if (scatter != null && scatter.isNotEmpty) {
      final all = [for (final point in scatter) ...point]..sort();
      low = all.first;
      high = all.last;
    }
    return ListView(
      children: [
        if (confusion != null)
          _card(
            'Confusion matrix',
            MatrixChart(
              labels: (confusion['labels'] as List).cast<String>(),
              matrix: [
                for (final row in confusion['matrix'] as List)
                  (row as List).cast<int>(),
              ],
            ),
          ),
        if (curves.isNotEmpty)
          _card(
            curves.length > 8
                ? 'Precision and recall (8 largest classes)'
                : 'Precision and recall',
            LineChart(
              series: [
                for (final c in curves.take(8))
                  ('${c['name']}', _points(c['points'])),
              ],
              xLabel: 'recall',
              yLabel: 'precision',
            ),
          ),
        if (byConfidence != null)
          _card(
            'Scores by confidence',
            LineChart(
              series: [
                for (final (i, name) in const [
                  'precision',
                  'recall',
                  'F1',
                ].indexed)
                  (
                    name,
                    [
                      for (final row in byConfidence)
                        if (row[i + 1] != null)
                          [
                            (row[0] as num).toDouble(),
                            (row[i + 1] as num).toDouble(),
                          ],
                    ],
                  ),
              ],
              xLabel: 'confidence threshold',
              yLabel: 'score',
            ),
          ),
        if (confidence != null)
          for (final (title, key) in const [
            ('Confidence of correct predictions', 'correct'),
            ('Confidence of wrong predictions', 'wrong'),
          ])
            _card(
              title,
              HistogramChart(
                min: 0,
                max: 1,
                counts: (confidence[key] as List).cast<int>(),
                unit: 'confidence',
              ),
            ),
        if (calibration != null)
          _card(
            'Calibration (on the grey line, confidence matches accuracy)',
            LineChart(
              series: [('model', _points(calibration))],
              xLabel: 'confidence',
              yLabel: 'accuracy',
              diagonal: true,
            ),
          ),
        if (scatter != null)
          _card(
            'Predicted against actual',
            LineChart(
              series: [('samples', scatter)],
              xLabel: 'actual',
              yLabel: 'predicted',
              xRange: (low, high),
              yRange: (low, high),
              diagonal: true,
              dots: true,
              height: 280,
            ),
          ),
        if (residuals != null)
          _card(
            'Errors (predicted minus actual)',
            HistogramChart(
              min: (residuals['min'] as num).toDouble(),
              max: (residuals['max'] as num).toDouble(),
              counts: (residuals['counts'] as List).cast<int>(),
              unit: 'error',
            ),
          ),
      ],
    );
  }

  Widget _samples(BuildContext context, _Json result) {
    final p = context.pal;
    final samples = _objects(result['samples']);
    String line(_Json s) => switch (result['task']) {
      'detection' =>
        '${s['correct_boxes']} correct · ${s['false_boxes']} false · '
            '${s['missed_boxes']} missed',
      'regression' => 'actual ${s['truth']} · predicted ${s['predicted']}',
      _ =>
        'truth ${s['truth']} · predicted ${s['predicted']} '
            '(${formatMetric('', s['confidence'])})',
    };
    return ListView.builder(
      itemCount: samples.length.clamp(0, _shown) + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return T(
            'Worst first, ${samples.length.clamp(0, _shown)} of '
            '${samples.length}. Choose one to see it.',
            size: 12,
            color: p.muted,
          );
        }
        final sample = samples[i - 1];
        return InkWell(
          onTap: () => _open(context, result, sample, line(sample)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 70,
                  child: MonoText('#${sample['id']}', size: 11),
                ),
                Expanded(child: T(line(sample), size: 12)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _open(BuildContext context, _Json result, _Json sample, String summary) {
    final dataset = widget.evaluations.datasets.entry(widget.run.datasetId);
    final predicted = [
      for (final b
          in sample['predicted'] is List
              ? sample['predicted'] as List
              : const [])
        ?DetectionBox.fromJson(b),
    ];
    showDialog<void>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Sample',
        width: 860,
        onClose: () => Navigator.pop(context),
        actions: [Btn(label: 'Close', onClick: () => Navigator.pop(context))],
        child: dataset == null
            ? const T('The dataset is no longer in the project.', size: 12.5)
            : FutureBuilder<SampleDetail>(
                future: widget.evaluations.datasets.backend.sample(
                  dataset.path,
                  sample['id'] as int,
                  options:
                      result['dataset_options'] as String? ??
                      optionsOf(dataset),
                  maxSide: 1280,
                ),
                builder: (context, snapshot) {
                  final found = snapshot.data;
                  if (snapshot.hasError) {
                    return const T(
                      'This sample could not be read.',
                      size: 12.5,
                    );
                  }
                  if (found == null) return const T('Reading…', size: 12.5);
                  Widget picture(String title, List<DetectionBox> boxes) =>
                      Expanded(
                        child: Column(
                          children: [
                            T(title, size: 12, weight: FontWeight.w600),
                            const SizedBox(height: 4),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 420),
                              child: DetectionView(
                                jpeg: found.image,
                                boxes: boxes,
                                aspectRatio: found.aspectRatio,
                              ),
                            ),
                          ],
                        ),
                      );
                  return Column(
                    children: [
                      T(summary, size: 12.5),
                      const SizedBox(height: 8),
                      if (found.image.isNotEmpty)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: result['task'] == 'detection'
                              ? [
                                  picture('Truth', found.boxes),
                                  const SizedBox(width: 10),
                                  picture('Predicted', predicted),
                                ]
                              : [picture(found.entry.name, const [])],
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

/// Completed runs side by side; the best value of each score is marked.
class CompareView extends StatelessWidget {
  const CompareView({super.key, required this.evaluations, required this.runs});

  final EvaluationsController evaluations;
  final List<EvaluationRun> runs;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<_Json>>(
    future: Future.wait([for (final r in runs) evaluations.result(r)]),
    builder: (context, snapshot) {
      final p = context.pal;
      final results = snapshot.data;
      if (snapshot.hasError) {
        return const Center(
          child: T('A result file could not be read.', size: 13),
        );
      }
      if (results == null) {
        return Center(child: T('Reading…', size: 12.5, color: p.muted));
      }
      const lower = {'mae', 'mse', 'rmse', 'calibration_error'};
      final keys = <String>{
        for (final r in results) ...(r['metrics'] as _Json).keys,
      }..remove('best_confidence');
      List<String> scores(String key, List<Object?> values) {
        final numbers = values.whereType<num>().toList()..sort();
        final best = numbers.length < 2
            ? null
            : lower.contains(key)
            ? numbers.first
            : numbers.last;
        return [
          for (final v in values)
            '${formatMetric(key, v)}${v != null && v == best ? '  ★' : ''}',
        ];
      }

      final names = <String>{
        for (final r in results)
          for (final c in _objects(r['classes'])) '${c['name']}',
      };
      final classKey = results.first['task'] == 'detection' ? 'ap50' : 'f1';
      final headings = [
        for (final run in runs) '${run.modelName} (${run.datasetName})',
      ];
      final mixed =
          {for (final r in runs) '${r.datasetId}:${r.split}'}.length > 1;
      return Container(
        color: p.bg,
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            if (mixed)
              const NoteBox(
                'These runs used different datasets or splits, so their scores '
                'are not directly comparable.',
                kind: NoteKind.warning,
              ),
            _card(
              'Scores',
              _table(
                p,
                ['score', ...headings],
                [
                  for (final key in keys)
                    [
                      _metricNames[key] ?? key,
                      ...scores(key, [
                        for (final r in results) (r['metrics'] as _Json)[key],
                      ]),
                    ],
                ],
              ),
            ),
            if (names.isNotEmpty)
              _card(
                'Per class ${classKey.toUpperCase()}',
                _table(
                  p,
                  ['class', ...headings],
                  [
                    for (final name in names)
                      [
                        name,
                        ...scores(classKey, [
                          for (final r in results)
                            _objects(r['classes'])
                                .where((c) => c['name'] == name)
                                .firstOrNull?[classKey],
                        ]),
                      ],
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
