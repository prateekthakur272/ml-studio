import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'command_shortcut.dart';

/// Stable ids of every command. Menus, shortcuts and the palette refer to
/// commands only by id.
abstract final class Cmd {
  static const about = 'app.about';
  static const checkUpdates = 'app.checkUpdates';
  static const developer = 'app.developer';
  static const reportIssue = 'app.reportIssue';
  static const releaseNotes = 'app.releaseNotes';
  static const settings = 'app.settings';
  static const palette = 'app.palette';
  static const showDataFolder = 'app.showDataFolder';
  static const showLogFile = 'app.showLogFile';
  static const quit = 'app.quit';

  static const themeToggle = 'theme.toggle';
  static const themeSystem = 'theme.system';
  static const themeDark = 'theme.dark';
  static const themeLight = 'theme.light';

  static const projectNew = 'project.new';
  static const projectOpenFolder = 'project.openFolder';
  static const projectClose = 'project.close';
  static const modelImport = 'model.import';
  static const datasetAdd = 'dataset.add';
  static const evaluationNew = 'evaluation.new';
  static const trainingNew = 'training.new';
  static const notebookNew = 'notebook.new';
  static const notebookRename = 'notebook.rename';
  static const packagesOpen = 'packages.open';
  static const tabClose = 'tab.close';

  static const toggleExplorer = 'view.toggleExplorer';
  static const toggleInspector = 'view.toggleInspector';
  static const toggleWarnings = 'view.toggleWarnings';
  static const togglePanel = 'view.togglePanel';

  static const workerStart = 'runtime.start';
  static const workerRestart = 'runtime.restart';
  static const workerStop = 'runtime.stop';
  static const workerSelfTest = 'runtime.selfTest';
  static const playgroundOpen = 'playground.open';
  static const benchmarkOpen = 'benchmark.open';
  static const compareOpen = 'compare.open';

  static const undo = 'edit.undo';
  static const redo = 'edit.redo';
  static const cut = 'edit.cut';
  static const copy = 'edit.copy';
  static const paste = 'edit.paste';
  static const selectAll = 'edit.selectAll';
}

/// What a command is: its words, icon and shortcut. Whether it can run now
/// depends on whether something has registered a handler for it.
@immutable
class CommandSpec {
  const CommandSpec(
    this.id,
    this.title,
    this.category,
    this.icon, {
    this.subtitle = '',
    this.shortcut,
    this.inPalette = true,
  });

  final String id;
  final String title;
  final String category;
  final IconData icon;
  final String subtitle;
  final CommandShortcut? shortcut;

  /// False for commands that only make sense from a menu (Edit actions).
  final bool inPalette;
}

CommandShortcut _k(
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) => CommandShortcut(key, shift: shift, alt: alt);

final List<CommandSpec> kCommandSpecs = [
  CommandSpec(
    Cmd.palette,
    'Command Palette…',
    'View',
    Icons.search_rounded,
    subtitle: 'Search every command and project',
    shortcut: _k(LogicalKeyboardKey.keyK),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.projectNew,
    'New Project…',
    'File',
    Icons.add_box_outlined,
    subtitle: 'Create a project folder',
    shortcut: _k(LogicalKeyboardKey.keyN),
  ),
  CommandSpec(
    Cmd.projectOpenFolder,
    'Open Folder…',
    'File',
    Icons.folder_open_outlined,
    subtitle: 'Open an existing project folder',
    shortcut: _k(LogicalKeyboardKey.keyO),
  ),
  CommandSpec(
    Cmd.modelImport,
    'Import Model…',
    'File',
    Icons.file_open_outlined,
    subtitle: 'Add a model file to the open project',
    shortcut: _k(LogicalKeyboardKey.keyI),
  ),
  CommandSpec(
    Cmd.tabClose,
    'Close Tab',
    'File',
    Icons.close_rounded,
    subtitle: 'Close the active editor tab',
    shortcut: _k(LogicalKeyboardKey.keyW),
  ),
  CommandSpec(
    Cmd.projectClose,
    'Close Project',
    'File',
    Icons.home_outlined,
    subtitle: 'Return to the start screen',
    shortcut: _k(LogicalKeyboardKey.keyW, shift: true),
  ),
  CommandSpec(
    Cmd.settings,
    'Settings…',
    'File',
    Icons.settings_outlined,
    subtitle: 'Appearance, startup, updates and runtime',
    shortcut: _k(LogicalKeyboardKey.comma),
  ),
  CommandSpec(Cmd.quit, 'Exit', 'File', Icons.exit_to_app_rounded),
  CommandSpec(
    Cmd.undo,
    'Undo',
    'Edit',
    Icons.undo_rounded,
    shortcut: _k(LogicalKeyboardKey.keyZ),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.redo,
    'Redo',
    'Edit',
    Icons.redo_rounded,
    shortcut: _k(LogicalKeyboardKey.keyZ, shift: true),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.cut,
    'Cut',
    'Edit',
    Icons.content_cut_rounded,
    shortcut: _k(LogicalKeyboardKey.keyX),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.copy,
    'Copy',
    'Edit',
    Icons.content_copy_rounded,
    shortcut: _k(LogicalKeyboardKey.keyC),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.paste,
    'Paste',
    'Edit',
    Icons.content_paste_rounded,
    shortcut: _k(LogicalKeyboardKey.keyV),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.selectAll,
    'Select All',
    'Edit',
    Icons.select_all_rounded,
    shortcut: _k(LogicalKeyboardKey.keyA),
    inPalette: false,
  ),
  CommandSpec(
    Cmd.toggleExplorer,
    'Toggle Explorer',
    'View',
    Icons.view_sidebar_outlined,
    subtitle: 'Show or hide the project explorer',
    shortcut: _k(LogicalKeyboardKey.keyB),
  ),
  CommandSpec(
    Cmd.toggleInspector,
    'Toggle Inspector',
    'View',
    Icons.info_outline_rounded,
    subtitle: 'Show or hide the properties inspector',
    shortcut: _k(LogicalKeyboardKey.keyB, alt: true),
  ),
  CommandSpec(
    Cmd.toggleWarnings,
    'Toggle Warnings',
    'View',
    Icons.warning_amber_rounded,
    subtitle: 'Show or hide import warnings',
    shortcut: _k(LogicalKeyboardKey.keyM, shift: true),
  ),
  CommandSpec(
    Cmd.togglePanel,
    'Toggle Tasks & Logs Panel',
    'View',
    Icons.terminal_rounded,
    subtitle: 'Show or hide the bottom panel',
    shortcut: _k(LogicalKeyboardKey.keyJ),
  ),
  CommandSpec(
    Cmd.themeToggle,
    'Toggle Dark / Light Theme',
    'View',
    Icons.brightness_medium_outlined,
    shortcut: _k(LogicalKeyboardKey.keyT, alt: true),
  ),
  CommandSpec(
    Cmd.themeSystem,
    'Theme: Match System',
    'View',
    Icons.brightness_auto_rounded,
  ),
  CommandSpec(Cmd.themeDark, 'Theme: Dark', 'View', Icons.dark_mode_rounded),
  CommandSpec(Cmd.themeLight, 'Theme: Light', 'View', Icons.light_mode_rounded),
  CommandSpec(
    Cmd.datasetAdd,
    'Add Dataset…',
    'File',
    Icons.dataset_outlined,
    subtitle: 'COCO, YOLO, Pascal VOC, class folders or CSV',
  ),
  CommandSpec(
    Cmd.notebookNew,
    'New Notebook',
    'File',
    Icons.menu_book_outlined,
    subtitle: 'A Jupyter notebook in this project',
  ),
  CommandSpec(
    Cmd.notebookRename,
    'Rename Notebook…',
    'File',
    Icons.drive_file_rename_outline_rounded,
    subtitle: 'The notebook that is open',
    shortcut: const CommandShortcut(LogicalKeyboardKey.f2, primary: false),
  ),
  CommandSpec(
    Cmd.packagesOpen,
    'Python Packages…',
    'Runtime',
    Icons.inventory_2_outlined,
    subtitle: 'Search, add and remove this project’s packages',
  ),
  CommandSpec(
    Cmd.trainingNew,
    'New Training Run…',
    'Runtime',
    Icons.model_training_rounded,
    subtitle: 'Train an image classifier on a dataset',
  ),
  CommandSpec(
    Cmd.evaluationNew,
    'New Evaluation…',
    'Runtime',
    Icons.bar_chart_rounded,
    subtitle: 'Score a model on a dataset',
  ),
  CommandSpec(
    Cmd.playgroundOpen,
    'Open in Playground',
    'Runtime',
    Icons.play_circle_outline_rounded,
    subtitle: 'Run the open model on your own input',
  ),
  CommandSpec(
    Cmd.benchmarkOpen,
    'Open Benchmark',
    'Runtime',
    Icons.speed_rounded,
    subtitle: 'Time the open model on an input',
  ),
  CommandSpec(
    Cmd.compareOpen,
    'Open Compare',
    'Runtime',
    Icons.compare_arrows_rounded,
    subtitle: 'Compare two models or providers on an input',
  ),
  CommandSpec(
    Cmd.workerStart,
    'Start Worker',
    'Runtime',
    Icons.play_arrow_rounded,
    subtitle: 'Start the Python worker',
  ),
  CommandSpec(
    Cmd.workerRestart,
    'Restart Worker',
    'Runtime',
    Icons.refresh_rounded,
    subtitle: 'Stop and start the Python worker',
  ),
  CommandSpec(
    Cmd.workerStop,
    'Stop Worker',
    'Runtime',
    Icons.stop_rounded,
    subtitle: 'Stop the Python worker',
  ),
  CommandSpec(
    Cmd.workerSelfTest,
    'Run Worker Self-Test',
    'Runtime',
    Icons.fact_check_outlined,
    subtitle: 'Verify the worker runs and cancels tasks',
  ),
  CommandSpec(
    Cmd.showLogFile,
    'Show Log File',
    'Help',
    Icons.description_outlined,
    subtitle: 'Reveal the application log',
  ),
  CommandSpec(
    Cmd.showDataFolder,
    'Show Data Folder',
    'Help',
    Icons.folder_outlined,
    subtitle: 'Reveal settings, logs and project database',
  ),
  CommandSpec(
    Cmd.checkUpdates,
    'Check for Updates…',
    'Help',
    Icons.system_update_alt_rounded,
    subtitle: 'Look for a newer release on GitHub',
  ),
  CommandSpec(
    Cmd.releaseNotes,
    'Release Notes',
    'Help',
    Icons.open_in_new_rounded,
    subtitle: 'Open the releases page',
  ),
  CommandSpec(
    Cmd.developer,
    'Developer…',
    'Help',
    Icons.code_rounded,
    subtitle: 'Author, repository and links',
  ),
  CommandSpec(
    Cmd.reportIssue,
    'Report an Issue…',
    'Help',
    Icons.bug_report_outlined,
    subtitle: 'Open a pre-filled GitHub issue',
  ),
  CommandSpec(
    Cmd.about,
    'About ML Studio',
    'Help',
    Icons.info_outline_rounded,
    subtitle: 'Version and environment',
  ),
];

final Map<String, CommandSpec> kCommandsById = {
  for (final spec in kCommandSpecs) spec.id: spec,
};
