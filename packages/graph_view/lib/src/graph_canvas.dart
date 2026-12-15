import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'scene.dart';

const _minScale = 0.005;
const _maxScale = 3.0;
const _textScale = 0.4;

/// Colours used by [GraphCanvas] to paint nodes and edges.
class GraphCanvasTheme {
  const GraphCanvasTheme({
    required this.nodeFill,
    required this.ioFill,
    required this.selectedFill,
    required this.border,
    required this.selectedBorder,
    required this.errorBorder,
    required this.edgeColor,
    required this.titleColor,
    required this.subtitleColor,
  });

  factory GraphCanvasTheme.fromColorScheme(ColorScheme colors) =>
      GraphCanvasTheme(
        nodeFill: colors.surfaceContainerHighest,
        ioFill: colors.secondaryContainer,
        selectedFill: colors.primaryContainer,
        border: colors.outlineVariant,
        selectedBorder: colors.primary,
        errorBorder: colors.error,
        edgeColor: colors.outline,
        titleColor: colors.onSurface,
        subtitleColor: colors.onSurfaceVariant,
      );

  final Color nodeFill;
  final Color ioFill;
  final Color selectedFill;
  final Color border;
  final Color selectedBorder;
  final Color errorBorder;
  final Color edgeColor;
  final Color titleColor;
  final Color subtitleColor;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphCanvasTheme &&
          nodeFill == other.nodeFill &&
          ioFill == other.ioFill &&
          selectedFill == other.selectedFill &&
          border == other.border &&
          selectedBorder == other.selectedBorder &&
          errorBorder == other.errorBorder &&
          edgeColor == other.edgeColor &&
          titleColor == other.titleColor &&
          subtitleColor == other.subtitleColor;

  @override
  int get hashCode => Object.hash(
    nodeFill,
    ioFill,
    selectedFill,
    border,
    selectedBorder,
    errorBorder,
    edgeColor,
    titleColor,
    subtitleColor,
  );
}

/// Pan and zoom state. `screen = scene * scale + offset`.
class GraphViewportController extends ChangeNotifier {
  double scale = 1;
  Offset offset = Offset.zero;
  Size _size = Size.zero;
  GraphScene? _fitted;

  Offset toScene(Offset screen) => (screen - offset) / scale;

  void pan(Offset delta) {
    offset += delta;
    notifyListeners();
  }

  /// Zooms keeping the scene point under [focus] (or the centre) in place.
  void zoom(double factor, [Offset? focus]) {
    final anchor = focus ?? _size.center(Offset.zero);
    final under = toScene(anchor);
    scale = (scale * factor).clamp(_minScale, _maxScale);
    offset = anchor - under * scale;
    notifyListeners();
  }

  void fit(GraphScene scene) {
    if (_size.isEmpty || scene.bounds.isEmpty) return;
    final bounds = scene.bounds.inflate(24);
    scale = min(
      _size.width / bounds.width,
      _size.height / bounds.height,
    ).clamp(_minScale, 1.0);
    offset = _size.center(Offset.zero) - bounds.center * scale;
    notifyListeners();
  }

  void centerOn(Rect rect) {
    scale = scale.clamp(0.8, _maxScale);
    offset = _size.center(Offset.zero) - rect.center * scale;
    notifyListeners();
  }
}

class GraphCanvas extends StatefulWidget {
  const GraphCanvas({
    super.key,
    required this.scene,
    required this.viewport,
    required this.selectedId,
    required this.onSelect,
    this.theme,
  });

  final GraphScene scene;
  final GraphViewportController viewport;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final GraphCanvasTheme? theme;

  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas> {
  double _gestureScale = 1;
  bool _dragging = false;

  GraphViewportController get _viewport => widget.viewport;

  void _tap(Offset local) {
    final point = _viewport.toScene(local);
    for (final node in widget.scene.nodes) {
      if (node.rect.contains(point)) return widget.onSelect(node.id);
    }
    widget.onSelect(null);
  }

  @override
  Widget build(BuildContext context) {
    final canvasTheme =
        widget.theme ??
        GraphCanvasTheme.fromColorScheme(Theme.of(context).colorScheme);
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport._size = constraints.biggest;
        if (!identical(_viewport._fitted, widget.scene)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || identical(_viewport._fitted, widget.scene)) return;
            _viewport._fitted = widget.scene;
            _viewport.fit(widget.scene);
          });
        }
        return ClipRect(
          child: MouseRegion(
            cursor: _dragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              // Mouse wheel and trackpad scroll zoom; trackpad pinch also zooms.
              onPointerSignal: (event) {
                if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                  _viewport.zoom(
                    exp(-event.scrollDelta.dy / 300),
                    event.localPosition,
                  );
                }
              },
              onPointerPanZoomStart: (_) => _gestureScale = 1,
              onPointerPanZoomUpdate: (event) {
                if (event.scale != _gestureScale) {
                  _viewport.zoom(
                    event.scale / _gestureScale,
                    event.localPosition,
                  );
                  _gestureScale = event.scale;
                } else if (event.localPanDelta.dy != 0) {
                  _viewport.zoom(
                    exp(event.localPanDelta.dy / 300),
                    event.localPosition,
                  );
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Exclude trackpad so two-finger scroll only zooms via Listener above.
                supportedDevices: const {
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                },
                onTapUp: (d) => _tap(d.localPosition),
                onPanStart: (_) => setState(() => _dragging = true),
                onPanUpdate: (d) => _viewport.pan(d.delta),
                onPanEnd: (_) => setState(() => _dragging = false),
                onPanCancel: () => setState(() => _dragging = false),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _GraphPainter(
                    widget.scene,
                    _viewport,
                    widget.selectedId,
                    canvasTheme,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.scene, this.viewport, this.selectedId, this.theme)
    : super(repaint: viewport);

  final GraphScene scene;
  final GraphViewportController viewport;
  final String? selectedId;
  final GraphCanvasTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = viewport.scale;
    // Only what overlaps the visible part of the scene is drawn.
    final visible = Rect.fromPoints(
      viewport.toScene(Offset.zero),
      viewport.toScene(size.bottomRight(Offset.zero)),
    ).inflate(8);
    canvas
      ..translate(viewport.offset.dx, viewport.offset.dy)
      ..scale(scale);

    final line = Paint()
      ..color = theme.edgeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    for (final (from, to) in scene.edges) {
      final a = scene.nodes[from].rect.bottomCenter;
      final b = scene.nodes[to].rect.topCenter;
      if (!Rect.fromPoints(a, b).inflate(1).overlaps(visible)) continue;
      if (scale < _textScale) {
        canvas.drawLine(a, b, line);
      } else {
        final mid = (a.dy + b.dy) / 2;
        canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..cubicTo(a.dx, mid, b.dx, mid, b.dx, b.dy),
          line,
        );
      }
    }

    for (final node in scene.nodes) {
      if (!node.rect.overlaps(visible)) continue;
      final selected = node.id == selectedId;
      final box = RRect.fromRectAndRadius(node.rect, const Radius.circular(8));
      final rawFill = selected
          ? theme.selectedFill
          : node.kind == SceneNodeKind.operator
          ? theme.nodeFill
          : theme.ioFill;
      final opaqueFill = rawFill.a < 1.0
          ? Color.alphaBlend(rawFill, theme.nodeFill.withValues(alpha: 1.0))
          : rawFill;
      canvas.drawRRect(box, Paint()..color = opaqueFill);
      canvas.drawRRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected || node.unknown ? 1.8 : 1.0
          ..color = node.unknown
              ? theme.errorBorder
              : selected
              ? theme.selectedBorder
              : theme.border,
      );
      if (scale < _textScale) continue;
      _text(
        canvas,
        node.unknown ? '${node.title} (unknown)' : node.title,
        node.rect.topLeft + const Offset(10, 6),
        TextStyle(
          color: theme.titleColor,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      );
      _text(
        canvas,
        node.subtitle,
        node.rect.topLeft + const Offset(10, 24),
        TextStyle(
          color: theme.subtitleColor,
          fontSize: 10.5,
          fontFamily: 'SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace',
        ),
      );
    }
  }

  void _text(Canvas canvas, String text, Offset at, TextStyle style) {
    TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )
      ..layout(maxWidth: 160)
      ..paint(canvas, at)
      ..dispose();
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.scene != scene || old.selectedId != selectedId || old.theme != theme;
}
