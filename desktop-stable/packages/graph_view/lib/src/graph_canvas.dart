import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'scene.dart';

const _minScale = 0.005;
const _maxScale = 3.0;
const _textScale = 0.4;
const _detailScale = 0.55;
const _edgeLabelScale = 0.6;
const _dimmed = 0.3;
const _headerHeight = 24.0;

/// Header colours by operator family; each carries white text.
const defaultCategoryColors = <OperatorCategory, Color>{
  OperatorCategory.convolution: Color(0xFF3B6FB6),
  OperatorCategory.activation: Color(0xFFB5483E),
  OperatorCategory.pooling: Color(0xFF3F8F5B),
  OperatorCategory.normalization: Color(0xFF7B5BB0),
  OperatorCategory.tensor: Color(0xFFA67C1E),
  OperatorCategory.math: Color(0xFF4F7F8F),
  OperatorCategory.other: Color(0xFF6B7280),
};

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
    this.categoryColors = defaultCategoryColors,
    this.inputColor = const Color(0xFF3F8F5B),
    this.outputColor = const Color(0xFF3B6FB6),
    this.headerTextColor = const Color(0xFFFFFFFF),
    this.weightFill = const Color(0x14808080),
    this.labelFill = const Color(0xFF2B2F36),
    this.lineageColor = const Color(0xFF4C8DFF),
    this.fontFamily,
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
        labelFill: colors.surface,
        lineageColor: colors.primary,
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
  final Map<OperatorCategory, Color> categoryColors;
  final Color inputColor;
  final Color outputColor;
  final Color headerTextColor;
  final Color weightFill;
  final Color labelFill;

  /// Edges between highlighted nodes.
  final Color lineageColor;

  /// Font of titles and summaries; null uses the platform default.
  final String? fontFamily;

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
          subtitleColor == other.subtitleColor &&
          mapEquals(categoryColors, other.categoryColors) &&
          inputColor == other.inputColor &&
          outputColor == other.outputColor &&
          headerTextColor == other.headerTextColor &&
          weightFill == other.weightFill &&
          labelFill == other.labelFill &&
          lineageColor == other.lineageColor &&
          fontFamily == other.fontFamily;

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
    Object.hashAll(categoryColors.values),
    inputColor,
    outputColor,
    headerTextColor,
    weightFill,
    labelFill,
    lineageColor,
    fontFamily,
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

  /// Puts the view back to a zoom and pan that were saved for [scene], in place of fitting it afresh.
  void restore(double scale, Offset offset, GraphScene scene) {
    this.scale = scale.clamp(_minScale, _maxScale);
    this.offset = offset;
    _fitted = scene;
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

  Size get size => _size;

  /// Pans just enough to bring [rect] fully into view, keeping the zoom.
  void ensureVisible(Rect rect, {double margin = 32}) {
    if (_size.isEmpty) return;
    final view = Rect.fromPoints(
      toScene(Offset.zero),
      toScene(_size.bottomRight(Offset.zero)),
    ).deflate(margin / scale);
    if (view.contains(rect.topLeft) && view.contains(rect.bottomRight)) {
      return;
    }
    centerOn(rect);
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
    this.focus,
    this.showEdgeLabels = false,
    this.onNavigate,
  });

  final GraphScene scene;
  final GraphViewportController viewport;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final GraphCanvasTheme? theme;

  /// Indices of nodes to emphasise; every other node is dimmed. Null shows
  /// every node normally.
  final Set<int>? focus;

  /// Draws each edge's dtype and shape when zoomed in far enough.
  final bool showEdgeLabels;

  /// Called for arrow keys while the canvas has keyboard focus.
  final ValueChanged<GraphDirection>? onNavigate;

  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas> {
  final _focusNode = FocusNode(debugLabel: 'GraphCanvas');
  double _gestureScale = 1;
  bool _dragging = false;

  GraphViewportController get _viewport => widget.viewport;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _tap(Offset local) {
    _focusNode.requestFocus();
    final point = _viewport.toScene(local);
    for (final node in widget.scene.nodes) {
      if (node.rect.contains(point)) return widget.onSelect(node.id);
    }
    widget.onSelect(null);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => GraphDirection.up,
      LogicalKeyboardKey.arrowDown => GraphDirection.down,
      LogicalKeyboardKey.arrowLeft => GraphDirection.left,
      LogicalKeyboardKey.arrowRight => GraphDirection.right,
      _ => null,
    };
    if (direction != null && widget.onNavigate != null) {
      widget.onNavigate!(direction);
      return KeyEventResult.handled;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.equal || LogicalKeyboardKey.add:
        _viewport.zoom(1.25);
      case LogicalKeyboardKey.minus:
        _viewport.zoom(1 / 1.25);
      case LogicalKeyboardKey.digit0:
        _viewport.fit(widget.scene);
      case LogicalKeyboardKey.escape:
        widget.onSelect(null);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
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
          child: Focus(
            focusNode: _focusNode,
            onKeyEvent: _key,
            child: MouseRegion(
              cursor: _dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.grab,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                // Mouse wheel and trackpad scroll zoom; trackpad pinch also zooms.
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      event.scrollDelta.dy != 0) {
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
                      widget.focus,
                      widget.showEdgeLabels,
                    ),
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

const _monoFamily =
    'SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace';

class _GraphPainter extends CustomPainter {
  _GraphPainter(
    this.scene,
    this.viewport,
    this.selectedId,
    this.theme,
    this.focus,
    this.showEdgeLabels,
  ) : super(repaint: viewport);

  final GraphScene scene;
  final GraphViewportController viewport;
  final String? selectedId;
  final GraphCanvasTheme theme;
  final Set<int>? focus;
  final bool showEdgeLabels;

  Color _fade(Color color, bool dim) =>
      dim ? color.withValues(alpha: color.a * _dimmed) : color;

  (Offset, Offset) _ends(int from, int to) {
    final a = scene.nodes[from].rect;
    final b = scene.nodes[to].rect;
    return scene.horizontal
        ? (a.centerRight, b.centerLeft)
        : (a.bottomCenter, b.topCenter);
  }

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

    _paintEdges(canvas, scale, visible);
    final highlighted = focus;
    for (final (i, node) in scene.nodes.indexed) {
      if (!node.rect.overlaps(visible)) continue;
      _paintNode(
        canvas,
        node,
        scale,
        highlighted != null && !highlighted.contains(i),
      );
    }
  }

  void _paintEdges(Canvas canvas, double scale, Rect visible) {
    final line = Paint()
      ..color = theme.edgeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    final dimLine = Paint()
      ..color = _fade(theme.edgeColor, true)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    final lit = Paint()
      ..color = theme.lineageColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final emphasis = focus;
    final labels = <(Offset, EdgeLabel)>[];
    for (final (i, (from, to)) in scene.edges.indexed) {
      final (a, b) = _ends(from, to);
      if (!Rect.fromPoints(a, b).inflate(1).overlaps(visible)) continue;
      final inFocus =
          emphasis != null && emphasis.contains(from) && emphasis.contains(to);
      final paint = emphasis == null
          ? line
          : inFocus
          ? lit
          : dimLine;
      if (scale < _textScale) {
        canvas.drawLine(a, b, paint);
        continue;
      }
      final path = Path()..moveTo(a.dx, a.dy);
      if (scene.horizontal) {
        final mid = (a.dx + b.dx) / 2;
        path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
      } else {
        final mid = (a.dy + b.dy) / 2;
        path.cubicTo(a.dx, mid, b.dx, mid, b.dx, b.dy);
      }
      canvas.drawPath(path, paint);
      if (showEdgeLabels &&
          scale >= _edgeLabelScale &&
          (emphasis == null || inFocus) &&
          scene.edgeLabels[i] != null) {
        labels.add((Offset.lerp(a, b, 0.5)!, scene.edgeLabels[i]!));
      }
    }
    for (final (at, label) in labels) {
      _paintEdgeLabel(canvas, at, label);
    }
  }

  void _paintEdgeLabel(Canvas canvas, Offset at, EdgeLabel label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label.text,
        style: TextStyle(
          color: theme.subtitleColor,
          fontSize: 9.5,
          fontFamily: _monoFamily,
          fontStyle: label.inferred ? FontStyle.italic : FontStyle.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 150);
    final box = Rect.fromCenter(
      center: at,
      width: painter.width + 8,
      height: painter.height + 3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(3)),
      Paint()..color = theme.labelFill.withValues(alpha: 0.92),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = theme.border,
    );
    painter
      ..paint(canvas, box.topLeft + const Offset(4, 1.5))
      ..dispose();
  }

  void _paintNode(Canvas canvas, SceneNode node, double scale, bool dim) {
    final selected = node.id == selectedId;
    final rect = node.rect;
    final box = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    final accent = switch (node.kind) {
      SceneNodeKind.input => theme.inputColor,
      SceneNodeKind.output => theme.outputColor,
      SceneNodeKind.operator =>
        theme.categoryColors[node.category] ??
            defaultCategoryColors[OperatorCategory.other]!,
    };
    final bodyFill = selected ? theme.selectedFill : theme.nodeFill;
    final opaqueFill = bodyFill.a < 1.0
        ? Color.alphaBlend(bodyFill, theme.nodeFill.withValues(alpha: 1.0))
        : bodyFill;
    // Opaque even when dimmed, so edges behind do not show through.
    canvas.drawRRect(box, Paint()..color = opaqueFill);

    final header = RRect.fromRectAndCorners(
      Rect.fromLTWH(rect.left, rect.top, rect.width, _headerHeight),
      topLeft: const Radius.circular(6),
      topRight: const Radius.circular(6),
    );
    // Zoomed far out, the whole node is a block of its family colour.
    final overview = scale < _textScale;
    canvas.drawRRect(
      overview ? box : header,
      Paint()..color = _fade(accent, dim),
    );
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected
            ? (2.5 / scale).clamp(1.8, 14.0)
            : (node.unknown ? 1.8 : 1.0)
        ..color = _fade(
          node.unknown
              ? theme.errorBorder
              : selected
              ? theme.selectedBorder
              : theme.border,
          dim,
        ),
    );
    if (overview) return;

    _text(
      canvas,
      node.unknown ? '${node.title} (unknown)' : node.title,
      rect.topLeft + const Offset(10, 5),
      TextStyle(
        color: _fade(theme.headerTextColor, dim),
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        fontFamily: theme.fontFamily,
      ),
      rect.width - 20,
    );
    var y = rect.top + _headerHeight + 3;
    _text(
      canvas,
      node.subtitle,
      Offset(rect.left + 10, y),
      TextStyle(
        color: _fade(theme.subtitleColor, dim),
        fontSize: 10.5,
        fontFamily: _monoFamily,
      ),
      rect.width - 20,
    );
    if (scale < _detailScale) return;
    y += 16;
    if (node.hasSummary) {
      _text(
        canvas,
        node.summary,
        Offset(rect.left + 10, y),
        TextStyle(
          color: _fade(theme.titleColor, dim),
          fontSize: 10.5,
          fontFamily: theme.fontFamily,
        ),
        rect.width - 20,
      );
      y += 16;
    }
    for (final weight in node.weights) {
      _paintWeight(
        canvas,
        weight,
        Rect.fromLTWH(rect.left + 6, y, rect.width - 12, 14),
        dim,
      );
      y += 15;
    }
    if (node.hiddenWeights > 0) {
      _text(
        canvas,
        '+${node.hiddenWeights} more stored tensor(s)',
        Offset(rect.left + 10, y),
        TextStyle(
          color: _fade(theme.subtitleColor, dim),
          fontSize: 9.5,
          fontFamily: theme.fontFamily,
        ),
        rect.width - 20,
      );
    }
  }

  void _paintWeight(Canvas canvas, SceneWeight weight, Rect row, bool dim) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(row, const Radius.circular(3)),
      Paint()..color = _fade(theme.weightFill, dim),
    );
    final muted = _fade(theme.subtitleColor, dim);
    final shape = TextPainter(
      text: TextSpan(
        text: weight.shape,
        style: TextStyle(
          color: _fade(theme.titleColor, dim),
          fontSize: 9.5,
          fontFamily: _monoFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    shape.paint(canvas, Offset(row.right - shape.width - 5, row.top + 1.5));
    var x = row.left + 5;
    if (weight.label.isNotEmpty) {
      final label = TextPainter(
        text: TextSpan(
          text: weight.label,
          style: TextStyle(
            color: _fade(theme.selectedBorder, dim),
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            fontFamily: theme.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 58);
      label.paint(canvas, Offset(x, row.top + 1.5));
      x += label.width + 6;
      label.dispose();
    }
    _text(
      canvas,
      weight.name,
      Offset(x, row.top + 1.5),
      TextStyle(color: muted, fontSize: 9.5, fontFamily: _monoFamily),
      max(0, row.right - shape.width - 12 - x),
    );
    shape.dispose();
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    TextStyle style,
    double width,
  ) {
    if (width <= 0) return;
    TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )
      ..layout(maxWidth: width)
      ..paint(canvas, at)
      ..dispose();
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.scene != scene ||
      old.selectedId != selectedId ||
      old.theme != theme ||
      !identical(old.focus, focus) ||
      old.showEdgeLabels != showEdgeLabels;
}
