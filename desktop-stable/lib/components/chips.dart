import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'modifiers.dart';
import 'text.dart';

/// The chip of the catalogue: a filter or a suggestion. Plain with a hairline; when [selected] it takes the accent's
/// container tone (and a tick, unless it has a [dot] or an [icon] of its own).
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.dot,
    this.icon,
    this.count,
    this.height = 28,
    this.maxLines = 1,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;

  /// A small coloured mark before the label.
  final Color? dot;
  final IconData? icon;

  /// A number after the label, in the muted tone.
  final String? count;
  final double height;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fg = selected ? p.selectedText : p.muted;
    return HoverBuilder(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: onTap,
      builder: (context, hovered) => Container(
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? p.selected
              : hovered
              ? p.hover
              : null,
          borderRadius: BorderRadius.circular(kRadiusControl),
          border: Border.all(color: selected ? Colors.transparent : p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ] else if (icon != null) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
            ] else if (selected) ...[
              Icon(Icons.check_rounded, size: 15, color: fg),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: T(
                label,
                size: 12.5,
                weight: FontWeight.w500,
                color: selected ? p.selectedText : (hovered ? p.text : p.muted),
                maxLines: maxLines,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              T(count!, size: 11, color: p.muted),
            ],
          ],
        ),
      ),
    );
  }
}
