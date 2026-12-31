import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/context_menu.dart';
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
    // The menu opens in the app's overlay, which is inside its navigator.
    final navigator = widget.navigatorKey.currentState?.overlay?.context;
    final box = button.findRenderObject() as RenderBox?;
    if (navigator == null || box == null) return;
    final origin = box.localToGlobal(Offset.zero);
    setState(() => _open = menu.label);
    await showContextMenu(
      navigator,
      Offset(origin.dx, origin.dy + box.size.height),
      _entries(menu.items),
      minWidth: 240,
    );
    if (mounted) setState(() => _open = null);
  }

  void _run(String id) {
    if (editCommandIds.contains(id)) {
      dispatchEditCommand(id);
    } else {
      widget.host.run(id);
    }
  }

  List<MenuAction?> _entries(List<MenuItemSpec> items) {
    final result = <MenuAction?>[];
    for (final item in items) {
      switch (item) {
        case MenuDivider():
          result.add(menuDivider);
        case MenuCommand(:final id):
          final spec = kCommandsById[id]!;
          final enabled =
              widget.host.isEnabled(id) || editCommandIds.contains(id);
          result.add(
            MenuAction(
              spec.title,
              spec.icon,
              enabled ? () => _run(id) : null,
              shortcut: spec.shortcut?.label(isMac: false),
            ),
          );
        case MenuSubmenu(:final label, :final items):
          // Flat sections keep the popup simple: a heading, then its items.
          result.add(MenuAction(label.toUpperCase(), null, null));
          result.addAll(_entries(items));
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
