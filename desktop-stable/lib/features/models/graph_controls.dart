import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/buttons.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'model_view_controller.dart';

BoxDecoration _floating(Pal p) => BoxDecoration(
  color: p.panel,
  borderRadius: BorderRadius.circular(kRadiusSurface),
  border: Border.all(color: p.border, width: 1),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.2),
      blurRadius: 10,
      offset: const Offset(0, 3),
    ),
  ],
);

/// Display options of the graph: edge labels, dependency highlight, direction.
class GraphOptionsBar extends StatelessWidget {
  const GraphOptionsBar({
    super.key,
    required this.controller,
    this.onOpenPlayground,
    this.onOpenBenchmark,
    this.onOpenCompare,
    this.playgroundReason,
    this.onEvaluate,
  });

  final ModelViewController controller;

  /// Opens the playground for this model; the button is hidden when null.
  final VoidCallback? onOpenPlayground;

  /// Opens the benchmark and the comparison of this model; the buttons are hidden when null.
  final VoidCallback? onOpenBenchmark;
  final VoidCallback? onOpenCompare;

  /// Why the model cannot be run; the button is then disabled.
  final String? playgroundReason;

  /// Starts an evaluation of this model on a dataset; hidden when null.
  final VoidCallback? onEvaluate;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: _floating(p),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBtn(
            key: const ValueKey('toggle-edge-labels'),
            tooltip: controller.showEdgeLabels
                ? 'Hide tensor types on edges'
                : 'Show tensor types on edges',
            icon: Icons.label_outline_rounded,
            size: 28,
            iconSize: 15,
            active: controller.showEdgeLabels,
            onClick: () => controller.setEdgeLabels(!controller.showEdgeLabels),
          ),
          const SizedBox(width: 2),
          IconBtn(
            key: const ValueKey('toggle-lineage'),
            tooltip: controller.highlightLineage
                ? 'Stop highlighting dependencies'
                : 'Highlight upstream and downstream nodes of the selection',
            icon: Icons.call_split_rounded,
            size: 28,
            iconSize: 15,
            active: controller.highlightLineage,
            onClick: () =>
                controller.setHighlightLineage(!controller.highlightLineage),
          ),
          const SizedBox(width: 2),
          IconBtn(
            key: const ValueKey('toggle-orientation'),
            tooltip: controller.horizontal
                ? 'Lay out top to bottom'
                : 'Lay out left to right',
            icon: controller.horizontal
                ? Icons.swap_horiz_rounded
                : Icons.swap_vert_rounded,
            size: 28,
            iconSize: 15,
            onClick: () => controller.setHorizontal(!controller.horizontal),
          ),
          if (onOpenPlayground != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: playgroundReason ?? 'Run the model on your own input',
              child: Btn(
                key: const ValueKey('open-playground'),
                label: 'Playground',
                icon: Icons.play_arrow_rounded,
                height: 28,
                outlined: true,
                onClick: playgroundReason == null ? onOpenPlayground : null,
              ),
            ),
          ],
          if (onOpenBenchmark != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: playgroundReason ?? 'Time the model on an input',
              child: Btn(
                key: const ValueKey('open-benchmark'),
                label: 'Benchmark',
                icon: Icons.speed_rounded,
                height: 28,
                outlined: true,
                onClick: playgroundReason == null ? onOpenBenchmark : null,
              ),
            ),
          ],
          if (onOpenCompare != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message:
                  playgroundReason ??
                  'Compare two models or providers on an input',
              child: Btn(
                key: const ValueKey('open-compare'),
                label: 'Compare',
                icon: Icons.compare_arrows_rounded,
                height: 28,
                outlined: true,
                onClick: playgroundReason == null ? onOpenCompare : null,
              ),
            ),
          ],
          if (onEvaluate != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: playgroundReason ?? 'Score the model on a dataset',
              child: Btn(
                key: const ValueKey('evaluate-model'),
                label: 'Evaluate',
                icon: Icons.bar_chart_rounded,
                height: 28,
                outlined: true,
                onClick: playgroundReason == null ? onEvaluate : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Zoom buttons with the current zoom level.
class ZoomControls extends StatelessWidget {
  const ZoomControls({
    super.key,
    required this.controller,
    required this.scene,
  });

  final ModelViewController controller;
  final GraphScene scene;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final viewport = controller.viewport;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: _floating(p),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBtn(
            tooltip: 'Zoom out',
            icon: Icons.remove_rounded,
            size: 28,
            iconSize: 15,
            onClick: () => viewport.zoom(1 / 1.25),
          ),
          SizedBox(
            width: 48,
            child: ListenableBuilder(
              listenable: viewport,
              builder: (context, _) => Tooltip(
                message: 'Zoom level',
                child: MonoText(
                  zoomLabel(viewport.scale),
                  key: const ValueKey('zoom-level'),
                  size: 11.5,
                  color: p.text,
                  selectable: false,
                ),
              ),
            ),
          ),
          IconBtn(
            tooltip: 'Zoom in',
            icon: Icons.add_rounded,
            size: 28,
            iconSize: 15,
            onClick: () => viewport.zoom(1.25),
          ),
          const SizedBox(width: 2),
          IconBtn(
            tooltip: 'Fit graph',
            icon: Icons.fit_screen_rounded,
            size: 28,
            iconSize: 15,
            onClick: () => viewport.fit(scene),
          ),
        ],
      ),
    );
  }
}

/// `100%`, or one decimal below 10% where whole numbers hide the change.
String zoomLabel(double scale) {
  final percent = scale * 100;
  return percent < 10
      ? '${percent.toStringAsFixed(1)}%'
      : '${percent.round()}%';
}

/// States what the dependency highlight covers.
class LineageBadge extends StatelessWidget {
  const LineageBadge({super.key, required this.controller});

  final ModelViewController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final counts = controller.lineageCounts;
    if (counts == null || !controller.highlightLineage) {
      return const SizedBox.shrink();
    }
    final (up, down) = counts;
    return Container(
      key: const ValueKey('lineage-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: _floating(p),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.arrow_upward_rounded, size: 13, color: p.muted),
          const SizedBox(width: 3),
          T('$up upstream', size: 11.5, color: p.text),
          const SizedBox(width: 10),
          Icon(Icons.arrow_downward_rounded, size: 13, color: p.muted),
          const SizedBox(width: 3),
          T('$down downstream', size: 11.5, color: p.text),
        ],
      ),
    );
  }
}
