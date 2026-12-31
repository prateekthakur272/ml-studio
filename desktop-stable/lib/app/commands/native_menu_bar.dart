import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/app_config.dart';
import 'app_command.dart';
import 'command_host.dart';
import 'edit_intents.dart';
import 'menu_model.dart';

bool get isMacPlatform =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

/// The native macOS menu bar, built from the same commands as the palette.
/// Elsewhere this widget only returns its child.
class NativeMenuBar extends StatelessWidget {
  const NativeMenuBar({super.key, required this.host, required this.child});

  final CommandHost host;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isMacPlatform) return child;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) =>
          PlatformMenuBar(menus: buildNativeMenus(host), child: child),
    );
  }
}

PlatformMenuItem _item(CommandHost host, String id) {
  final spec = kCommandsById[id]!;
  final isEdit = editCommandIds.contains(id);
  return PlatformMenuItem(
    label: spec.title,
    shortcut: spec.shortcut?.activator(isMac: true),
    // Edit actions go to the focused field; others run only when registered,
    // and a null handler greys the item out.
    onSelected: isEdit
        ? () => dispatchEditCommand(id)
        : (host.isEnabled(id) ? () => host.run(id) : null),
  );
}

List<PlatformMenuItem> _convert(CommandHost host, List<MenuItemSpec> items) {
  // Native menus group items instead of drawing dividers.
  final groups = <PlatformMenuItemGroup>[];
  var current = <PlatformMenuItem>[];
  void flush() {
    if (current.isNotEmpty) {
      groups.add(PlatformMenuItemGroup(members: current));
      current = [];
    }
  }

  for (final item in items) {
    switch (item) {
      case MenuDivider():
        flush();
      case MenuCommand(:final id):
        current.add(_item(host, id));
      case MenuSubmenu(:final label, :final items):
        current.add(PlatformMenu(label: label, menus: _convert(host, items)));
    }
  }
  flush();
  return groups;
}

List<PlatformMenuItem> buildNativeMenus(CommandHost host) => [
  PlatformMenu(
    label: AppConfig.name,
    menus: [
      PlatformMenuItemGroup(
        members: [
          _item(host, Cmd.about),
          _item(host, Cmd.developer),
          _item(host, Cmd.checkUpdates),
        ],
      ),
      PlatformMenuItemGroup(members: [_item(host, Cmd.settings)]),
      const PlatformMenuItemGroup(
        members: [
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.servicesSubmenu,
          ),
        ],
      ),
      const PlatformMenuItemGroup(
        members: [
          PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.hideOtherApplications,
          ),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.showAllApplications,
          ),
        ],
      ),
      const PlatformMenuItemGroup(
        members: [
          PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
        ],
      ),
    ],
  ),
  for (final menu in kMacMenus)
    PlatformMenu(label: menu.label, menus: _convert(host, menu.items)),
  const PlatformMenu(
    label: 'Window',
    menus: [
      PlatformMenuItemGroup(
        members: [
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.minimizeWindow,
          ),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.zoomWindow,
          ),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.toggleFullScreen,
          ),
        ],
      ),
      PlatformMenuItemGroup(
        members: [
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
          ),
        ],
      ),
    ],
  ),
  PlatformMenu(label: 'Help', menus: _convert(host, kMacHelpItems)),
];
