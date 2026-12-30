import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/buttons.dart';
import '../../components/dot_pattern.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'graph_controls.dart';
import 'model_view_controller.dart';
import 'node_filters.dart';

/// Search and node list beside the graph canvas, styled in DevSpace's language.
class ModelView extends StatefulWidget {
  const ModelView({
    super.key,
    required this.controller,
    this.onOpenPlayground,
    this.onOpenBenchmark,
    this.onOpenCompare,
    this.onEvaluate,
    this.playgroundReason,
  });

  final ModelViewController controller;

  /// Opens the playground for this model; the button is hidden when null.
  final VoidCallback? onOpenPlayground;
  final VoidCallback? onOpenBenchmark;
  final VoidCallback? onOpenCompare;
  final VoidCallback? onEvaluate;

  /// Why the model cannot be run; the button is then disabled.
  final String? playgroundReason;

  @override
  State<ModelView> createState() => _ModelViewState();
}

class _ModelViewState extends State<ModelView> {
  bool _warningsExpanded = false;

  ModelViewController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.error case final error?) {
          return Container(
            color: p.bg,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const Positioned.fill(
                  child: RepaintBoundary(child: DotPatternBackground()),
                ),
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: p.panel,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: p.err.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 26,
                          color: p.err,
                        ),
                        const SizedBox(height: 10),
                        T(
                          '${error.message} (ref ${error.diagnosticId})',
                          size: 13,
                          color: p.text,
                          align: TextAlign.center,
                          maxLines: 4,
                        ),
                        const SizedBox(height: 14),
                        Btn(
                          label: 'Retry',
                          icon: Icons.refresh_rounded,
                          primary: true,
                          onClick: controller.load,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final scene = controller.scene;
        final ir = controller.ir;
        if (controller.loading || scene == null || ir == null) {
          return Container(
            color: p.bg,
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.accent,
                ),
              ),
            ),
          );
        }
        return Column(
          children: [
            if (ir.warnings.isNotEmpty)
              DrawBottomBorder(
                color: p.warn.withValues(alpha: 0.35),
                child: Container(
                  color: p.warn.withValues(alpha: 0.10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      HoverBuilder(
                        cursor: SystemMouseCursors.click,
                        onTap: () => setState(
                          () => _warningsExpanded = !_warningsExpanded,
                        ),
                        builder: (context, _) => Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 15,
                                color: p.warn,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: T(
                                  '${ir.supportLevel} support · ${ir.warnings.length} warning(s)',
                                  size: 12.5,
                                  weight: FontWeight.w500,
                                  color: p.text,
                                ),
                              ),
                              Icon(
                                _warningsExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                size: 16,
                                color: p.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_warningsExpanded)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(37, 0, 14, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final warning in ir.warnings)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: T(
                                    '• $warning',
                                    size: 12,
                                    color: p.muted,
                                    maxLines: 3,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) => Row(
                  children: [
                    if (size.maxWidth >= 480) ...[
                      SizedBox(
                        width: 240,
                        child: DrawRightBorder(
                          color: p.border,
                          child: _navigator(context),
                        ),
                      ),
                    ],
                    Expanded(child: _canvas(context, scene)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _navigator(BuildContext context) {
    final p = context.pal;
    final matches = controller.matches;
    final graphs = controller.ir!.graphs;
    return Container(
      color: p.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (graphs.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: p.field,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: p.border, width: 1),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    dropdownColor: p.panel,
                    style: TextStyle(fontSize: 12.5, color: p.text),
                    value: controller.graph!.id,
                    items: [
                      for (final graph in graphs)
                        DropdownMenuItem(
                          value: graph.id,
                          child: T(
                            graph.parentNode == null
                                ? 'Main graph'
                                : 'Subgraph ${graph.name}',
                            size: 12.5,
                            color: p.text,
                          ),
                        ),
                    ],
                    onChanged: (id) => controller.showGraph(id!),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: CompactTextField(
              fieldKey: const ValueKey('node-search'),
              initialValue: controller.query,
              prefixIcon: Icons.search_rounded,
              hintText: 'Name, operator or tensor',
              onChanged: controller.search,
            ),
          ),
          CategoryFilter(controller: controller),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(
              children: [
                T(
                  'NODES',
                  size: 10.5,
                  weight: FontWeight.w700,
                  color: p.muted,
                  letterSpacing: 0.7,
                ),
                const Spacer(),
                T('${matches.length} node(s)', size: 11, color: p.muted),
              ],
            ),
          ),
          if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: T(
                'No nodes match the current search and filters.',
                size: 12,
                color: p.muted,
                maxLines: 3,
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              itemCount: matches.length,
              itemExtent: 48,
              itemBuilder: (context, index) {
                final node = matches[index];
                final selected = node.id == controller.selectedId;
                return HoverBuilder(
                  cursor: SystemMouseCursors.click,
                  onTap: () => controller.select(node.id, reveal: true),
                  builder: (context, hovered) => Container(
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? p.accent.withValues(alpha: 0.14)
                          : (hovered ? p.hover : Colors.transparent),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 28,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: switch (node.kind) {
                              SceneNodeKind.input => p.ok,
                              SceneNodeKind.output => p.accent,
                              SceneNodeKind.operator =>
                                defaultCategoryColors[node.category],
                            },
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              T(
                                node.title,
                                size: 12.5,
                                weight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: selected ? p.accent : p.text,
                                maxLines: 1,
                              ),
                              const SizedBox(height: 1),
                              MonoText(
                                node.subtitle,
                                size: 10.5,
                                color: p.muted,
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _canvas(BuildContext context, GraphScene scene) {
    final p = context.pal;
    final viewport = controller.viewport;
    final graphTheme = GraphCanvasTheme(
      nodeFill: p.panel,
      ioFill: p.field,
      selectedFill: Color.alphaBlend(
        p.accent.withValues(alpha: p.dark ? 0.22 : 0.14),
        p.panel,
      ),
      border: p.border,
      selectedBorder: p.accent,
      errorBorder: p.err,
      edgeColor: p.muted.withValues(alpha: 0.65),
      titleColor: p.text,
      subtitleColor: p.muted,
      inputColor: p.ok,
      outputColor: p.accent,
      labelFill: p.panel,
      lineageColor: p.accent,
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    );

    return Container(
      color: p.bg,
      child: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(child: DotPatternBackground()),
          ),
          Positioned.fill(
            child: GraphCanvas(
              scene: scene,
              viewport: viewport,
              selectedId: controller.selectedId,
              onSelect: controller.select,
              theme: graphTheme,
              focus: controller.focus,
              showEdgeLabels: controller.showEdgeLabels,
              onNavigate: controller.navigate,
            ),
          ),
          Positioned(
            left: 12,
            top: 12,
            child: LineageBadge(controller: controller),
          ),
          Positioned(
            right: 12,
            top: 12,
            child: GraphOptionsBar(
              controller: controller,
              onOpenPlayground: widget.onOpenPlayground,
              onOpenBenchmark: widget.onOpenBenchmark,
              onOpenCompare: widget.onOpenCompare,
              playgroundReason: widget.playgroundReason,
              onEvaluate: widget.onEvaluate,
            ),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: ZoomControls(controller: controller, scene: scene),
          ),
        ],
      ),
    );
  }
}
