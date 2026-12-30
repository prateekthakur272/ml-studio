import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/context_menu.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// One thing a segment of the jump bar can switch to: a sibling of what is open.
class JumpItem {
  const JumpItem({
    required this.label,
    required this.icon,
    required this.open,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback open;

  /// It is what is open now.
  final bool selected;
}

/// A step of the path to the open editor (the project, a folder such as `notebooks/`, the item). Clicking it lists its
/// siblings to switch to; one with no siblings just opens.
class JumpSegment {
  const JumpSegment({
    required this.label,
    required this.icon,
    this.siblings = const [],
    this.onTap,
  });

  final String label;
  final IconData icon;
  final List<JumpItem> siblings;
  final VoidCallback? onTap;
}

/// The bar above an editor that says where it is in the project, like a build system's jump bar: back and forward through
/// the editors you have been in, and the path with a menu of siblings at each step.
class JumpBar extends StatelessWidget {
  const JumpBar({
    super.key,
    required this.segments,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
  });

  final List<JumpSegment> segments;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onBack;
  final VoidCallback onForward;

  void _open(BuildContext context, JumpSegment s) {
    if (s.siblings.isEmpty) {
      s.onTap?.call();
      return;
    }
    final box = context.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height));
    showContextMenu(
      context,
      at,
      [
        for (final item in s.siblings)
          MenuAction(
            item.selected ? '${item.label}  ✓' : item.label,
            item.icon,
            item.open,
          ),
      ],
      title: s.label,
      titleIcon: s.icon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      key: const ValueKey('jump-bar'),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          IconBtn(
            key: const ValueKey('jump-back'),
            tooltip: 'Go back',
            icon: Icons.chevron_left_rounded,
            size: 22,
            iconSize: 16,
            onClick: canGoBack ? onBack : null,
          ),
          IconBtn(
            key: const ValueKey('jump-forward'),
            tooltip: 'Go forward',
            icon: Icons.chevron_right_rounded,
            size: 22,
            iconSize: 16,
            onClick: canGoForward ? onForward : null,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, s) in segments.indexed) ...[
                    if (i > 0)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 13,
                        color: p.muted,
                      ),
                    Builder(
                      builder: (context) => HoverBuilder(
                        key: ValueKey('jump-segment-$i'),
                        cursor: SystemMouseCursors.click,
                        onTap: () => _open(context, s),
                        builder: (context, hovered) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: hovered ? p.hover : null,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                s.icon,
                                size: 12,
                                color: i == segments.length - 1
                                    ? p.accent
                                    : p.muted,
                              ),
                              const SizedBox(width: 5),
                              T(
                                s.label,
                                size: 11.5,
                                weight: i == segments.length - 1
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: i == segments.length - 1
                                    ? p.text
                                    : p.muted,
                                maxLines: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
