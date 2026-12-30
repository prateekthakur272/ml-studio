import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'text.dart';

/// Labelled horizontal bars, longest first as given, with their values.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.rows});

  /// Label, value and a note shown after the value.
  final List<(String, int, String)> rows;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final most = rows.fold(1, (m, r) => r.$2 > m ? r.$2 : m);
    return LayoutBuilder(
      builder: (context, box) {
        // The notes come last and give way first: they are shown only when the bar keeps a fair length.
        final room = box.maxWidth;
        final labelWidth = (room * 0.3).clamp(80.0, 140.0);
        final noteWidth = ((room - labelWidth - 60 - 16) * 0.5).clamp(
          0.0,
          170.0,
        );
        final showNotes = room - labelWidth - 60 - 16 - noteWidth >= 90;
        return Column(
          children: [
            for (final (label, value, note) in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: labelWidth,
                      child: T(label, size: 12, maxLines: 1),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: value / most,
                          child: Container(
                            height: 12,
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: 60, child: MonoText('$value', size: 11.5)),
                    if (showNotes && note.isNotEmpty)
                      SizedBox(
                        width: noteWidth,
                        child: T(note, size: 11, color: p.muted, maxLines: 1),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Vertical bars over equal-width bins, with the range on the axis. Hovering a
/// bar gives its bin and count.
class HistogramChart extends StatelessWidget {
  const HistogramChart({
    super.key,
    required this.min,
    required this.max,
    required this.counts,
    required this.unit,
  });

  final double min;
  final double max;
  final List<int> counts;
  final String unit;

  static String number(double v) => v == v.roundToDouble() && v.abs() < 1e7
      ? v.round().toString()
      : v.toStringAsPrecision(3);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final most = counts.fold(1, (m, c) => c > m ? c : m);
    final width = (max - min) / (counts.isEmpty ? 1 : counts.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        T('count (highest $most)', size: 10.5, color: p.muted),
        const SizedBox(height: 4),
        SizedBox(
          height: 90,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < counts.length; i++)
                Expanded(
                  child: Tooltip(
                    message:
                        '${number(min + i * width)} to '
                        '${number(min + (i + 1) * width)} $unit: ${counts[i]}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: counts[i] == 0 ? 1 : 2 + 88 * counts[i] / most,
                      color: p.accent.withValues(alpha: 0.75),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            MonoText(number(min), size: 10.5, color: p.muted),
            Expanded(
              child: T(
                unit,
                size: 10.5,
                color: p.muted,
                align: TextAlign.center,
              ),
            ),
            MonoText(number(max), size: 10.5, color: p.muted),
          ],
        ),
      ],
    );
  }
}

/// Lines over x and y from 0 to 1 unless told otherwise, with a legend.
class LineChart extends StatelessWidget {
  const LineChart({
    super.key,
    required this.series,
    required this.xLabel,
    required this.yLabel,
    this.xRange = const (0, 1),
    this.yRange = const (0, 1),
    this.diagonal = false,
    this.dots = false,
    this.height = 200,
  });

  /// Name and `[x, y]` points of each line.
  final List<(String, List<List<double>>)> series;
  final String xLabel;
  final String yLabel;
  final (double, double) xRange;
  final (double, double) yRange;

  /// Draws y = x, where a perfect model would lie.
  final bool diagonal;

  /// Points only, for a scatter plot.
  final bool dots;
  final double height;

  static Color color(int index) =>
      HSLColor.fromAHSL(1, (210 + index * 67) % 360, 0.7, 0.55).toColor();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    String n(double v) => HistogramChart.number(v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        T(
          '$yLabel, ${n(yRange.$1)} to ${n(yRange.$2)}',
          size: 10.5,
          color: p.muted,
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _LinePainter(
              series,
              xRange,
              yRange,
              diagonal,
              dots,
              p.border,
              p.muted,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            MonoText(n(xRange.$1), size: 10.5, color: p.muted),
            Expanded(
              child: T(
                xLabel,
                size: 10.5,
                color: p.muted,
                align: TextAlign.center,
              ),
            ),
            MonoText(n(xRange.$2), size: 10.5, color: p.muted),
          ],
        ),
        if (series.length > 1)
          Wrap(
            spacing: 10,
            children: [
              for (var i = 0; i < series.length; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 3, color: color(i)),
                    const SizedBox(width: 4),
                    T(series[i].$1, size: 11),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(
    this.series,
    this.xRange,
    this.yRange,
    this.diagonal,
    this.dots,
    this.grid,
    this.guide,
  );

  final List<(String, List<List<double>>)> series;
  final (double, double) xRange;
  final (double, double) yRange;
  final bool diagonal;
  final bool dots;
  final Color grid;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4, x = size.width * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    double span((double, double) r) => r.$2 == r.$1 ? 1 : r.$2 - r.$1;
    Offset at(List<double> v) => Offset(
      (v[0] - xRange.$1) / span(xRange) * size.width,
      size.height - (v[1] - yRange.$1) / span(yRange) * size.height,
    );
    if (diagonal) {
      canvas.drawLine(
        Offset(0, size.height),
        Offset(size.width, 0),
        Paint()
          ..color = guide
          ..strokeWidth = 1,
      );
    }
    for (var i = 0; i < series.length; i++) {
      final points = [for (final v in series[i].$2) at(v)];
      final paint = Paint()
        ..color = LineChart.color(i)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      if (dots) {
        for (final point in points) {
          canvas.drawCircle(point, 1.5, paint);
        }
      } else if (points.isNotEmpty) {
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (final point in points.skip(1)) {
          path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.series != series;
}

/// A confusion matrix: rows are the truth, columns the prediction. Cells are
/// shaded by their share of the row.
class MatrixChart extends StatelessWidget {
  const MatrixChart({super.key, required this.labels, required this.matrix});

  final List<String> labels;
  final List<List<int>> matrix;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    const cell = 46.0;
    Widget name(String text, double width) => SizedBox(
      width: width,
      child: Tooltip(
        message: text,
        child: T(text, size: 10.5, color: p.muted, maxLines: 1),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T('rows: truth · columns: predicted', size: 10.5, color: p.muted),
          const SizedBox(height: 4),
          Row(
            children: [
              const SizedBox(width: 110),
              for (final label in labels) name(label, cell),
            ],
          ),
          for (var i = 0; i < matrix.length; i++)
            Row(
              children: [
                name(labels[i], 110),
                for (var j = 0; j < matrix[i].length; j++)
                  Container(
                    width: cell,
                    height: 24,
                    alignment: Alignment.center,
                    color: (i == j ? p.accent : p.warn).withValues(
                      alpha:
                          0.85 *
                          matrix[i][j] /
                          matrix[i].fold(1, (a, b) => a > b ? a : b),
                    ),
                    child: MonoText('${matrix[i][j]}', size: 11),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
