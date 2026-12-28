import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'text.dart';

/// One entry of a right-click menu.
class MenuAction {
  const MenuAction(
    this.label,
    this.icon,
    this.onSelected, {
    this.danger = false,
    this.shortcut,
  });

  final String label;
  final IconData icon;

  /// Null shows the entry greyed out.
  final VoidCallback? onSelected;
  final bool danger;

  /// A hint shown at the right, such as `⌘⌫`. It does not bind the key.
  final String? shortcut;
}

/// A line between groups of entries.
const menuDivider = null;

/// Opens a menu at [position] (a pointer position in global coordinates) and
/// runs the chosen entry. Dividers at the start, the end or doubled are
/// dropped, so callers can leave out groups without tidying the list.
Future<void> showContextMenu(
  BuildContext context,
  Offset position,
  List<MenuAction?> actions,
) async {
  final tidy = <MenuAction?>[];
  for (final action in actions) {
    if (action == null && (tidy.isEmpty || tidy.last == null)) continue;
    tidy.add(action);
  }
  while (tidy.isNotEmpty && tidy.last == null) {
    tidy.removeLast();
  }
  if (tidy.isEmpty) return;

  final pal = context.pal;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final entries = <PopupMenuEntry<VoidCallback>>[];
  for (final action in tidy) {
    if (action == null) {
      entries.add(const PopupMenuDivider(height: 9));
      continue;
    }
    final colour = action.onSelected == null
        ? pal.muted.withValues(alpha: 0.6)
        : action.danger
        ? pal.err
        : pal.text;
    entries.add(
      PopupMenuItem<VoidCallback>(
        value: action.onSelected,
        enabled: action.onSelected != null,
        height: 32,
        child: Row(
          children: [
            Icon(
              action.icon,
              size: 15,
              color: action.danger && action.onSelected != null
                  ? pal.err
                  : pal.muted,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: T(action.label, size: 12.5, color: colour, maxLines: 1),
            ),
            if (action.shortcut != null) ...[
              const SizedBox(width: 18),
              T(action.shortcut!, size: 11, color: pal.muted),
            ],
          ],
        ),
      ),
    );
  }
  final chosen = await showMenu<VoidCallback>(
    context: context,
    color: pal.panel,
    constraints: const BoxConstraints(minWidth: 220, maxWidth: 340),
    position: RelativeRect.fromRect(
      position & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: entries,
  );
  chosen?.call();
}
