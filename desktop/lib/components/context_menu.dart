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
    this.note,
  });

  final String label;
  final IconData icon;

  /// Null shows the entry greyed out.
  final VoidCallback? onSelected;
  final bool danger;

  /// A hint shown at the right, such as `⌘⌫`. It does not bind the key.
  final String? shortcut;

  /// A few words at the right saying why an entry is greyed out, such as
  /// "needs a dataset".
  final String? note;
}

/// A line between groups of entries.
const menuDivider = null;

/// Opens a menu at [position] (a pointer position in global coordinates) and
/// runs the chosen entry. [title] names what was clicked, in a header.
/// Dividers at the start, the end or doubled are dropped, so callers can leave
/// out groups without tidying the list.
Future<void> showContextMenu(
  BuildContext context,
  Offset position,
  List<MenuAction?> actions, {
  String? title,
  IconData? titleIcon,
}) async {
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
  final entries = <PopupMenuEntry<VoidCallback>>[
    if (title != null) ContextMenuHeader(title, icon: titleIcon),
    for (final action in tidy)
      action == null ? const ContextMenuDivider() : ContextMenuRow(action),
  ];
  final chosen = await showMenu<VoidCallback>(
    context: context,
    color: pal.panel,
    surfaceTintColor: Colors.transparent,
    shadowColor: Colors.black.withValues(alpha: pal.dark ? 0.6 : 0.22),
    elevation: 14,
    menuPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: pal.border),
    ),
    constraints: const BoxConstraints(minWidth: 230, maxWidth: 360),
    position: RelativeRect.fromRect(
      position & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: entries,
  );
  chosen?.call();
}

/// Names what the menu is about, above its entries.
class ContextMenuHeader extends PopupMenuEntry<VoidCallback> {
  const ContextMenuHeader(this.title, {super.key, this.icon});

  final String title;
  final IconData? icon;

  @override
  double get height => 30;

  @override
  bool represents(VoidCallback? value) => false;

  @override
  State<ContextMenuHeader> createState() => _HeaderState();
}

class _HeaderState extends State<ContextMenuHeader> {
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      child: Row(
        children: [
          if (widget.icon != null) ...[
            Icon(widget.icon, size: 13, color: p.muted),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: T(
              widget.title,
              size: 11,
              weight: FontWeight.w600,
              color: p.muted,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class ContextMenuDivider extends PopupMenuEntry<VoidCallback> {
  const ContextMenuDivider({super.key});

  @override
  double get height => 11;

  @override
  bool represents(VoidCallback? value) => false;

  @override
  State<ContextMenuDivider> createState() => _DividerState();
}

class _DividerState extends State<ContextMenuDivider> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    child: Divider(height: 1, thickness: 1, color: context.pal.border),
  );
}

/// An entry: an icon, the words, and at the right a note or a shortcut. It
/// lights up under the pointer or the keyboard.
class ContextMenuRow extends PopupMenuEntry<VoidCallback> {
  const ContextMenuRow(this.action, {super.key});

  final MenuAction action;

  @override
  double get height => 32;

  @override
  bool represents(VoidCallback? value) => value == action.onSelected;

  @override
  State<ContextMenuRow> createState() => _RowState();
}

class _RowState extends State<ContextMenuRow> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final action = widget.action;
    final enabled = action.onSelected != null;
    final accent = action.danger ? p.err : p.accent;
    final text = !enabled
        ? p.muted.withValues(alpha: 0.65)
        : action.danger
        ? p.err
        : p.text;
    final iconColour = !enabled
        ? p.muted.withValues(alpha: 0.5)
        : _lit || action.danger
        ? accent
        : p.muted;
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        hoverColor: Colors.transparent,
        splashColor: accent.withValues(alpha: 0.12),
        highlightColor: Colors.transparent,
        focusColor: Colors.transparent,
        onFocusChange: (focused) => setState(() => _lit = focused),
        onHover: (hovered) => setState(() => _lit = hovered),
        onTap: enabled
            ? () => Navigator.pop<VoidCallback>(context, action.onSelected)
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: enabled && _lit
                ? accent.withValues(alpha: p.dark ? 0.16 : 0.09)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(action.icon, size: 16, color: iconColour),
              const SizedBox(width: 10),
              Expanded(
                child: T(
                  action.label,
                  size: 12.5,
                  color: text,
                  weight: _lit && enabled ? FontWeight.w500 : FontWeight.w400,
                  maxLines: 1,
                ),
              ),
              if (!enabled && action.note != null) ...[
                const SizedBox(width: 14),
                T(
                  action.note!,
                  size: 11,
                  color: p.muted.withValues(alpha: 0.8),
                  maxLines: 1,
                ),
              ] else if (action.shortcut != null) ...[
                const SizedBox(width: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: p.border),
                  ),
                  child: T(action.shortcut!, size: 10.5, color: p.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
