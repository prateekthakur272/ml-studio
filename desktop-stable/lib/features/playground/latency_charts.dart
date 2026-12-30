import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/text.dart';
import '../../theme/theme.dart';
import 'playground_widgets.dart';

/// How the counted runs spread over time, as bars, with the median and the
/// 95th percentile marked.
class LatencyHistogramChart extends StatelessWidget {
  const LatencyHistogramChart({
    super.key,
    required this.histogram,
    required this.p50,
    required this.p95,
    this.height = 96,
  });

  final LatencyHistogram histogram;
  final double p50;
  final double p95;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _HistogramPainter(
              histogram: histogram,
              p50: p50,
              p95: p95,
              bar: p.accent,
              axis: p.border,
              median: p.ok,
              tail: p.warn,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            T(fmtMs(histogram.low), size: 10.5, color: p.muted),
            const Spacer(),
            _Key(color: p.ok, label: 'p50'),
            const SizedBox(width: 10),
            _Key(color: p.warn, label: 'p95'),
            const Spacer(),
            T(fmtMs(histogram.high), size: 10.5, color: p.muted),
          ],
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 2, color: color),
      const SizedBox(width: 4),
      T(label, size: 10.5, color: context.pal.muted),
    ],
  );
}

class _HistogramPainter extends CustomPainter {
  _HistogramPainter({
    required this.histogram,
    required this.p50,
    required this.p95,
    required this.bar,
    required this.axis,
    required this.median,
    required this.tail,
  });

  final LatencyHistogram histogram;
  final double p50;
  final double p95;
  final Color bar, axis, median, tail;

  @override
  void paint(Canvas canvas, Size size) {
    final counts = histogram.counts;
    final peak = counts.fold<int>(0, (a, b) => a > b ? a : b);
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()
        ..color = axis
        ..strokeWidth = 1,
    );
    if (peak == 0) return;
    final slot = size.width / counts.length;
    final paint = Paint()..color = bar.withValues(alpha: 0.75);
    for (var i = 0; i < counts.length; i++) {
      if (counts[i] == 0) continue;
      final h = (size.height - 2) * counts[i] / peak;
      canvas.drawRect(
        Rect.fromLTWH(i * slot + 1, size.height - 1 - h, slot - 2, h),
        paint,
      );
    }
    final span = histogram.high - histogram.low;
    void mark(double value, Color color) {
      final x = span <= 0
          ? size.width / 2
          : ((value - histogram.low) / span * size.width).clamp(
              0.0,
              size.width,
            );
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = color
          ..strokeWidth = 1.5,
      );
    }

    mark(p50, median);
    mark(p95, tail);
  }

  @override
  bool shouldRepaint(_HistogramPainter old) =>
      old.histogram != histogram ||
      old.p50 != p50 ||
      old.p95 != p95 ||
      old.bar != bar;
}

/// The wall time of each run in order, as a line; used while a benchmark runs
/// and for the finished run-by-run view.
class LatencySparkline extends StatelessWidget {
  const LatencySparkline({super.key, required this.values, this.height = 56});

  final List<double> values;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _SparkPainter(values, p.accent, p.border),
        size: Size.infinite,
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.line, this.axis);

  final List<double> values;
  final Color line, axis;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = axis,
    );
    if (values.length < 2) return;
    var low = values.first, high = values.first;
    for (final v in values) {
      if (v < low) low = v;
      if (v > high) high = v;
    }
    final span = high - low <= 0 ? 1.0 : high - low;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = (size.height - 4) * (1 - (values[i] - low) / span) + 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values.length != values.length || old.line != line;
}
