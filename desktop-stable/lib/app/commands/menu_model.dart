import 'app_command.dart';

/// One entry of a menu: a command, a divider, or a submenu.
sealed class MenuItemSpec {
  const MenuItemSpec();
}

class MenuCommand extends MenuItemSpec {
  const MenuCommand(this.id);
  final String id;
}

class MenuDivider extends MenuItemSpec {
  const MenuDivider();
}

class MenuSubmenu extends MenuItemSpec {
  const MenuSubmenu(this.label, this.items);
  final String label;
  final List<MenuItemSpec> items;
}

class MenuSpec {
  const MenuSpec(this.label, this.items);
  final String label;
  final List<MenuItemSpec> items;
}

const _div = MenuDivider();

const _editItems = <MenuItemSpec>[
  MenuCommand(Cmd.undo),
  MenuCommand(Cmd.redo),
  _div,
  MenuCommand(Cmd.cut),
  MenuCommand(Cmd.copy),
  MenuCommand(Cmd.paste),
  MenuCommand(Cmd.selectAll),
];

const _fileNewItems = <MenuItemSpec>[
  MenuCommand(Cmd.projectNew),
  MenuCommand(Cmd.projectOpenFolder),
  _div,
  MenuCommand(Cmd.modelImport),
  MenuCommand(Cmd.datasetAdd),
  MenuCommand(Cmd.notebookNew),
  MenuCommand(Cmd.workflowNew),
  MenuCommand(Cmd.presetNew),
  _div,
  MenuCommand(Cmd.notebookRename),
  MenuCommand(Cmd.projectSettings),
  MenuCommand(Cmd.projectReveal),
  MenuCommand(Cmd.projectCopyPath),
  _div,
  MenuCommand(Cmd.tabClose),
  MenuCommand(Cmd.tabCloseOthers),
  MenuCommand(Cmd.projectClose),
];

const _viewItems = <MenuItemSpec>[
  MenuCommand(Cmd.palette),
  _div,
  MenuCommand(Cmd.showProject),
  MenuCommand(Cmd.toggleWarnings),
  MenuCommand(Cmd.showRuns),
  _div,
  MenuCommand(Cmd.toggleExplorer),
  MenuCommand(Cmd.toggleInspector),
  MenuCommand(Cmd.togglePanel),
  _div,
  MenuSubmenu('Theme', [
    MenuCommand(Cmd.themeSystem),
    MenuCommand(Cmd.themeDark),
    MenuCommand(Cmd.themeLight),
  ]),
  MenuCommand(Cmd.themeToggle),
];

const _goItems = <MenuItemSpec>[
  MenuCommand(Cmd.projectOverview),
  _div,
  MenuCommand(Cmd.goBack),
  MenuCommand(Cmd.goForward),
  _div,
  MenuCommand(Cmd.tabPrevious),
  MenuCommand(Cmd.tabNext),
];

const _runtimeItems = <MenuItemSpec>[
  MenuCommand(Cmd.playgroundOpen),
  MenuCommand(Cmd.benchmarkOpen),
  MenuCommand(Cmd.compareOpen),
  _div,
  MenuCommand(Cmd.trainingNew),
  MenuCommand(Cmd.evaluationNew),
  _div,
  MenuCommand(Cmd.packagesOpen),
  _div,
  MenuCommand(Cmd.workerStart),
  MenuCommand(Cmd.workerRestart),
  MenuCommand(Cmd.workerStop),
  MenuCommand(Cmd.workerSelfTest),
];

/// Menus shared by the macOS menu bar and the in-window bar. The macOS
/// application menu (About, Settings, Quit) and Window menu are native and
/// built separately; Windows and Linux fold About, Settings and Exit into
/// File and Help.
const List<MenuSpec> kMacMenus = [
  MenuSpec('File', [..._fileNewItems, _div, MenuCommand(Cmd.showDataFolder)]),
  MenuSpec('Edit', _editItems),
  MenuSpec('View', _viewItems),
  MenuSpec('Go', _goItems),
  MenuSpec('Runtime', _runtimeItems),
];

const List<MenuItemSpec> kMacHelpItems = [
  MenuCommand(Cmd.palette),
  MenuCommand(Cmd.shortcuts),
  _div,
  MenuCommand(Cmd.releaseNotes),
  MenuCommand(Cmd.showDataFolder),
  MenuCommand(Cmd.showLogFile),
  _div,
  MenuCommand(Cmd.developer),
  MenuCommand(Cmd.reportIssue),
  _div,
  MenuCommand(Cmd.about),
];

const List<MenuSpec> kWindowMenus = [
  MenuSpec('File', [
    ..._fileNewItems,
    _div,
    MenuCommand(Cmd.settings),
    MenuCommand(Cmd.showDataFolder),
    _div,
    MenuCommand(Cmd.quit),
  ]),
  MenuSpec('Edit', _editItems),
  MenuSpec('View', _viewItems),
  MenuSpec('Go', _goItems),
  MenuSpec('Runtime', _runtimeItems),
  MenuSpec('Help', [
    MenuCommand(Cmd.palette),
    MenuCommand(Cmd.shortcuts),
    _div,
    MenuCommand(Cmd.checkUpdates),
    MenuCommand(Cmd.releaseNotes),
    _div,
    MenuCommand(Cmd.showDataFolder),
    MenuCommand(Cmd.showLogFile),
    _div,
    MenuCommand(Cmd.developer),
    MenuCommand(Cmd.reportIssue),
    _div,
    MenuCommand(Cmd.about),
  ]),
];
