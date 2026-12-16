import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'model_view_controller.dart';

/// Operator-family chips that filter the node list and dim the graph. The dot
/// shows the colour the family has on the canvas.
class CategoryFilter extends StatelessWidget {
  const CategoryFilter({super.key, required this.controller});

  final ModelViewController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final used = {
      for (final node in controller.graph?.nodes ?? const <IrNode>[])
        node.category,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (final category in OperatorCategory.values)
            if (used.contains(category))
              _Chip(
                key: ValueKey('category-${category.name}'),
                label: category.label,
                color: defaultCategoryColors[category]!,
                active: controller.categories.contains(category),
                onTap: () => controller.toggleCategory(category),
              ),
          if (controller.hasFilter)
            HoverBuilder(
              cursor: SystemMouseCursors.click,
              onTap: controller.clearFilters,
              builder: (context, hovered) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: T(
                  'Clear filters',
                  key: const ValueKey('clear-filters'),
                  size: 11,
                  color: hovered ? p.text : p.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.color,
    required this.active,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: active
              ? color.withValues(alpha: 0.2)
              : (hovered ? p.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? color : p.border,
            width: active ? 1.2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            T(
              label,
              size: 10.5,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? p.text : p.muted,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }
}
