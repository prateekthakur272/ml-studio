import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'app_command.dart';
import 'command_host.dart';
import 'edit_intents.dart';
import 'menu_model.dart';
import 'native_menu_bar.dart';

/// Windows and Linux draw their own menu bar inside the window and handle
/// the shortcuts in Flutter. macOS has the native bar instead.
bool get usesInWindowMenus =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Binds every enabled command's shortcut on Windows and Linux.
class CommandShortcuts extends StatelessWidget {
  const CommandShortcuts({super.key, required this.host, required this.child});

  final CommandHost host;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!usesInWindowMenus) return child;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) => CallbackShortcuts(
        bindings: {
          for (final spec in kCommandSpecs)
            // Text editing shortcuts are the focused field's own.
            if (spec.shortcut != null &&
                !editCommandIds.contains(spec.id) &&
                host.isEnabled(spec.id))
              spec.shortcut!.activator(isMac: isMacPlatform): () =>
                  host.run(spec.id),
        },
        child: child,
      ),
    );
  }
}

/// A slim menu bar for the top of the window.
class WindowMenuBar extends StatefulWidget {
  const WindowMenuBar({
    super.key,
    required this.host,
    required this.navigatorKey,
  });

  final CommandHost host;

  /// Popups open on the app's navigator, which sits below this bar.
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<WindowMenuBar> createState() => _WindowMenuBarState();
}

class _WindowMenuBarState extends State<WindowMenuBar> {
  String? _open;

  Future<void> _show(BuildContext button, MenuSpec menu) async {
    final navigator = widget.navigatorKey.currentContext;
    final box = button.findRenderObject() as RenderBox?;
    if (navigator == null || box == null) return;
    final p = context.pal;
    final overlay = MediaQuery.sizeOf(navigator);
    final origin = box.localToGlobal(Offset.zero);
    setState(() => _open = menu.label);
    final chosen = await showMenu<String>(
      context: navigator,
      color: p.panel,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 380),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(
          origin.dx,
          origin.dy + box.size.height,
          box.size.width,
          0,
        ),
        Offset.zero & overlay,
      ),
      items: _entries(p, menu.items),
    );
    if (mounted) setState(() => _open = null);
    if (chosen == null) return;
    if (editCommandIds.contains(chosen)) {
      dispatchEditCommand(chosen);
    } else {
      widget.host.run(chosen);
    }
  }

  List<PopupMenuEntry<String>> _entries(Pal p, List<MenuItemSpec> items) {
    final result = <PopupMenuEntry<String>>[];
    for (final item in items) {
      switch (item) {
        case MenuDivider():
          result.add(const PopupMenuDivider(height: 8));
        case MenuCommand(:final id):
          final spec = kCommandsById[id]!;
          final enabled =
              widget.host.isEnabled(id) || editCommandIds.contains(id);
          final shortcut = spec.shortcut?.label(isMac: false);
          result.add(
            PopupMenuItem<String>(
              value: id,
              enabled: enabled,
              height: 30,
              child: Row(
                children: [
                  Icon(spec.icon, size: 14, color: p.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: T(
                      spec.title,
                      size: 12,
                      maxLines: 1,
                      color: enabled ? p.text : p.muted,
                    ),
                  ),
                  if (shortcut != null && enabled)
                    T(shortcut, size: 11, color: p.muted, maxLines: 1),
                ],
              ),
            ),
          );
        case MenuSubmenu(:final label, :final items):
          // Flat sections keep the popup simple: a heading, then its items.
          result.add(
            PopupMenuItem<String>(
              enabled: false,
              height: 22,
              child: T(label.toUpperCase(), size: 10, color: p.muted),
            ),
          );
          result.addAll(_entries(p, items));
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return DrawBottomBorder(
      color: p.border,
      child: Container(
        height: 26,
        color: p.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: ListenableBuilder(
          listenable: widget.host,
          builder: (context, _) => Row(
            children: [
              for (final menu in kWindowMenus)
                Builder(
                  builder: (button) {
                    final active = _open == menu.label;
                    return HoverBuilder(
                      cursor: SystemMouseCursors.click,
                      onTap: () => _show(button, menu),
                      builder: (context, hovered) => Container(
                        alignment: Alignment.center,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: active || hovered
                              ? p.hover
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: T(
                          menu.label,
                          size: 11.5,
                          weight: FontWeight.w500,
                          color: active || hovered ? p.text : p.muted,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
