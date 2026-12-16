import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The situations the app illustrates. Each is a small abstract scene in the
/// same language as the app icon: soft blobs, thin links and glossy nodes.
enum IllustrationKind {
  /// Nothing here yet.
  empty,

  /// A search or filter matched nothing.
  noResults,

  /// Something worked.
  success,

  /// Something failed.
  error,

  /// No connection.
  offline,

  /// A newer version exists.
  update,

  /// Something is in progress.
  working,

  /// The application itself (About).
  brand,

  /// Needs attention before continuing.
  warning,

  /// Logs and console output.
  console,

  /// Background tasks.
  tasks,
}

/// A decorative, non-interactive picture. It carries no information the
/// surrounding text does not, so it is hidden from screen readers.
class Illustration extends StatelessWidget {
  const Illustration(this.kind, {super.key, this.size = 96});

  final IllustrationKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: IllustrationPainter(kind, p)),
      ),
    );
  }
}

/// Paints a scene in a unit square, scaled to the widget.
class IllustrationPainter extends CustomPainter {
  IllustrationPainter(this.kind, this.pal);

  final IllustrationKind kind;
  final Pal pal;

  Color get _violet =>
      Color.lerp(pal.accent, const Color(0xFF7C5CFF), 0.65) ?? pal.accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas
      ..save()
      ..scale(s);
    _scene(canvas);
    canvas.restore();
  }

  // ---- building blocks (unit coordinates) ---------------------------------

  void _blob(Canvas canvas, Offset center, double radius, Color color) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: pal.dark ? 0.30 : 0.22),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  void _link(
    Canvas canvas,
    Offset a,
    Offset b, {
    Color? color,
    bool dashed = false,
    double width = 0.012,
  }) {
    final paint = Paint()
      ..color = (color ?? pal.muted).withValues(alpha: pal.dark ? 0.55 : 0.5)
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (!dashed) {
      canvas.drawLine(a, b, paint);
      return;
    }
    const dash = 0.035;
    final length = (b - a).distance;
    final step = (b - a) / length;
    for (var d = 0.0; d < length; d += dash * 2) {
      canvas.drawLine(
        a + step * d,
        a + step * math.min(d + dash, length),
        paint,
      );
    }
  }

  /// A glossy sphere: a base gradient, a highlight at the top left, and a soft
  /// shadow underneath.
  void _sphere(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(
      c + Offset(r * 0.12, r * 0.28),
      r * 1.05,
      Paint()
        ..color = Colors.black.withValues(alpha: pal.dark ? 0.35 : 0.14)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.35),
    );
    final light = Color.lerp(color, Colors.white, 0.65)!;
    final dark = Color.lerp(color, const Color(0xFF1B1446), 0.25)!;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.45),
          radius: 1.05,
          colors: [light, color, dark],
          stops: const [0, 0.5, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c + Offset(-r * 0.34, -r * 0.38),
      r * 0.22,
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );
  }

  /// A hollow, dashed node: a place something will go.
  void _ghost(Canvas canvas, Offset c, double r) {
    final paint = Paint()
      ..color = pal.muted.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.012;
    const dashes = 12;
    for (var i = 0; i < dashes; i++) {
      final start = i * 2 * math.pi / dashes;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        start,
        math.pi / dashes,
        false,
        paint,
      );
    }
  }

  Paint _stroke(Color color, {double width = 0.03}) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  // ---- scenes -------------------------------------------------------------

  void _scene(Canvas canvas) {
    const mid = Offset(0.5, 0.5);
    _blob(
      canvas,
      mid,
      0.5,
      kind == IllustrationKind.error ? pal.err : pal.accent,
    );
    switch (kind) {
      case IllustrationKind.empty:
        const a = Offset(0.3, 0.62),
            b = Offset(0.7, 0.62),
            c = Offset(0.5, 0.3);
        _link(canvas, a, c, dashed: true);
        _link(canvas, b, c, dashed: true);
        _link(canvas, a, b, dashed: true);
        _ghost(canvas, a, 0.08);
        _ghost(canvas, b, 0.08);
        _sphere(canvas, c, 0.1, pal.accent);
        // A small plus: add the first one.
        canvas
          ..drawLine(
            const Offset(0.5, 0.58),
            const Offset(0.5, 0.7),
            _stroke(pal.muted, width: 0.022),
          )
          ..drawLine(
            const Offset(0.44, 0.64),
            const Offset(0.56, 0.64),
            _stroke(pal.muted, width: 0.022),
          );
      case IllustrationKind.noResults:
        const nodes = [
          Offset(0.22, 0.3),
          Offset(0.4, 0.2),
          Offset(0.7, 0.28),
          Offset(0.78, 0.6),
          Offset(0.3, 0.7),
        ];
        _link(canvas, nodes[0], nodes[1]);
        _link(canvas, nodes[1], nodes[2]);
        _link(canvas, nodes[2], nodes[3]);
        _link(canvas, nodes[0], nodes[4]);
        for (final n in nodes) {
          _sphere(canvas, n, 0.05, _violet);
        }
        const lens = Offset(0.52, 0.52);
        canvas.drawCircle(
          lens,
          0.17,
          Paint()..color = pal.panel.withValues(alpha: 0.7),
        );
        canvas
          ..drawCircle(lens, 0.17, _stroke(pal.accent, width: 0.035))
          ..drawLine(
            const Offset(0.64, 0.64),
            const Offset(0.78, 0.78),
            _stroke(pal.accent, width: 0.05),
          )
          ..drawLine(
            const Offset(0.45, 0.45),
            const Offset(0.59, 0.59),
            _stroke(pal.muted, width: 0.022),
          );
      case IllustrationKind.success:
        const side = [
          Offset(0.2, 0.3),
          Offset(0.82, 0.25),
          Offset(0.15, 0.7),
          Offset(0.86, 0.68),
        ];
        for (final n in side) {
          _link(canvas, n, mid, color: pal.ok);
        }
        for (final n in side) {
          _sphere(canvas, n, 0.045, _violet);
        }
        _sphere(canvas, mid, 0.21, pal.ok);
        canvas.drawPath(
          Path()
            ..moveTo(0.41, 0.51)
            ..lineTo(0.48, 0.58)
            ..lineTo(0.61, 0.43),
          _stroke(Colors.white, width: 0.045),
        );
      case IllustrationKind.error:
        const left = Offset(0.24, 0.5), right = Offset(0.76, 0.5);
        _link(canvas, left, const Offset(0.4, 0.5), color: pal.err);
        _link(canvas, const Offset(0.6, 0.5), right, color: pal.err);
        _link(canvas, left, const Offset(0.3, 0.24));
        _link(canvas, right, const Offset(0.72, 0.76));
        _sphere(canvas, const Offset(0.3, 0.24), 0.045, _violet);
        _sphere(canvas, const Offset(0.72, 0.76), 0.045, _violet);
        _sphere(canvas, left, 0.085, pal.accent);
        _sphere(canvas, right, 0.085, pal.accent);
        // The break: a spark between the loose ends.
        final spark = _stroke(pal.err, width: 0.03);
        canvas
          ..drawLine(const Offset(0.44, 0.4), const Offset(0.56, 0.6), spark)
          ..drawLine(const Offset(0.56, 0.4), const Offset(0.44, 0.6), spark);
      case IllustrationKind.offline:
        const a = Offset(0.2, 0.62),
            b = Offset(0.8, 0.62),
            c = Offset(0.5, 0.3);
        _link(canvas, a, c, dashed: true);
        _link(canvas, b, c, dashed: true);
        _sphere(canvas, a, 0.07, pal.muted);
        _sphere(canvas, b, 0.07, pal.muted);
        _sphere(canvas, c, 0.09, _violet);
        canvas.drawLine(
          const Offset(0.3, 0.2),
          const Offset(0.7, 0.82),
          _stroke(pal.warn, width: 0.035),
        );
      case IllustrationKind.update:
        const base = [Offset(0.3, 0.74), Offset(0.7, 0.74), Offset(0.5, 0.62)];
        _link(canvas, base[0], base[2]);
        _link(canvas, base[1], base[2]);
        for (final n in base) {
          _sphere(canvas, n, 0.05, _violet);
        }
        _sphere(canvas, const Offset(0.5, 0.36), 0.17, pal.accent);
        canvas.drawPath(
          Path()
            ..moveTo(0.5, 0.45)
            ..lineTo(0.5, 0.28)
            ..moveTo(0.43, 0.35)
            ..lineTo(0.5, 0.28)
            ..lineTo(0.57, 0.35),
          _stroke(Colors.white, width: 0.04),
        );
      case IllustrationKind.working:
        const count = 8;
        for (var i = 0; i < count; i++) {
          final angle = i * 2 * math.pi / count - math.pi / 2;
          final n = mid + Offset(math.cos(angle), math.sin(angle)) * 0.3;
          final next =
              mid +
              Offset(
                    math.cos(angle + 2 * math.pi / count),
                    math.sin(angle + 2 * math.pi / count),
                  ) *
                  0.3;
          _link(canvas, n, next);
          _link(canvas, n, mid, dashed: true);
        }
        for (var i = 0; i < count; i++) {
          final angle = i * 2 * math.pi / count - math.pi / 2;
          final n = mid + Offset(math.cos(angle), math.sin(angle)) * 0.3;
          _sphere(
            canvas,
            n,
            0.03 + 0.012 * (i / count),
            i < 5 ? pal.accent : _violet,
          );
        }
        _sphere(canvas, mid, 0.07, pal.accent);
      case IllustrationKind.brand:
        // Two mirrored hemispheres of nodes, echoing the app icon.
        const left = [
          Offset(0.38, 0.28),
          Offset(0.24, 0.42),
          Offset(0.3, 0.62),
          Offset(0.42, 0.74),
          Offset(0.4, 0.5),
        ];
        Offset flip(Offset o) => Offset(1 - o.dx, o.dy);
        final right = [for (final n in left) flip(n)];
        for (final group in [left, right]) {
          for (var i = 0; i < group.length - 1; i++) {
            _link(canvas, group[i], group[i + 1]);
          }
          _link(canvas, group[0], group[4]);
          _link(canvas, group[1], group[4]);
          _link(canvas, group[2], group[4]);
        }
        _link(canvas, left[4], right[4], color: pal.accent);
        for (final n in [...left, ...right]) {
          _sphere(canvas, n, 0.04, _violet);
        }
        _sphere(canvas, const Offset(0.5, 0.5), 0.05, pal.accent);
      case IllustrationKind.warning:
        _link(
          canvas,
          const Offset(0.2, 0.72),
          const Offset(0.8, 0.72),
          dashed: true,
        );
        _sphere(canvas, const Offset(0.2, 0.72), 0.05, _violet);
        _sphere(canvas, const Offset(0.8, 0.72), 0.05, _violet);
        final triangle = Path()
          ..moveTo(0.5, 0.2)
          ..lineTo(0.76, 0.66)
          ..lineTo(0.24, 0.66)
          ..close();
        canvas
          ..drawPath(triangle, Paint()..color = pal.warn.withValues(alpha: 0.2))
          ..drawPath(triangle, _stroke(pal.warn, width: 0.035))
          ..drawLine(
            const Offset(0.5, 0.34),
            const Offset(0.5, 0.5),
            _stroke(pal.warn, width: 0.04),
          );
        canvas.drawCircle(
          const Offset(0.5, 0.58),
          0.025,
          Paint()..color = pal.warn,
        );
      case IllustrationKind.console:
        final panel = RRect.fromRectAndRadius(
          const Rect.fromLTWH(0.18, 0.26, 0.64, 0.48),
          const Radius.circular(0.06),
        );
        canvas
          ..drawRRect(panel, Paint()..color = pal.panel.withValues(alpha: 0.85))
          ..drawRRect(panel, _stroke(pal.border, width: 0.015))
          ..drawPath(
            Path()
              ..moveTo(0.28, 0.42)
              ..lineTo(0.37, 0.5)
              ..lineTo(0.28, 0.58),
            _stroke(pal.accent, width: 0.035),
          )
          ..drawLine(
            const Offset(0.44, 0.58),
            const Offset(0.62, 0.58),
            _stroke(pal.muted, width: 0.03),
          );
        _sphere(canvas, const Offset(0.8, 0.26), 0.045, _violet);
        _sphere(canvas, const Offset(0.2, 0.76), 0.04, pal.accent);
      case IllustrationKind.tasks:
        const ys = [0.3, 0.5, 0.7];
        for (var i = 0; i < ys.length; i++) {
          final done = i < 2;
          _link(canvas, Offset(0.3, ys[i]), Offset(0.78, ys[i]), dashed: !done);
          _sphere(canvas, Offset(0.3, ys[i]), 0.065, done ? pal.ok : _violet);
          if (done) {
            canvas.drawPath(
              Path()
                ..moveTo(0.27, ys[i])
                ..lineTo(0.295, ys[i] + 0.025)
                ..lineTo(0.335, ys[i] - 0.025),
              _stroke(Colors.white, width: 0.022),
            );
          }
        }
    }
  }

  @override
  bool shouldRepaint(IllustrationPainter old) =>
      old.kind != kind || old.pal != pal;
}
