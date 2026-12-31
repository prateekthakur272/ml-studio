import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/chips.dart';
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
              AppChip(
                key: ValueKey('category-${category.name}'),
                label: category.label,
                dot: defaultCategoryColors[category]!,
                selected: controller.categories.contains(category),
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
