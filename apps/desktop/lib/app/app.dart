import 'package:material_ui/material_ui.dart';

import '../core/log.dart';
import '../features/models/model_list.dart';
import '../features/models/models_controller.dart';
import '../features/projects/launcher_window.dart';
import '../features/projects/project_views.dart';
import '../features/projects/projects_controller.dart';
import '../features/tasks/tasks_controller.dart';
import '../theme/theme.dart';
import 'shell.dart';
import 'window_manager.dart';

/// Single-window root host switching between the VS Code-style Start Screen and
/// the active project IDE workspace.
class MlStudioApp extends StatefulWidget {
  const MlStudioApp({
    super.key,
    required this.projects,
    required this.tasks,
    required this.log,
    required this.pickDirectory,
    required this.models,
    required this.pickModelFile,
    this.themeController,
    this.windowController,
  });

  final ProjectsController projects;
  final TasksController tasks;
  final LogStore log;
  final DirectoryPicker pickDirectory;
  final ModelsController models;
  final ModelFilePicker pickModelFile;
  final ThemeController? themeController;
  final DesktopWindowController? windowController;

  @override
  State<MlStudioApp> createState() => _MlStudioAppState();
}

class _MlStudioAppState extends State<MlStudioApp> {
  late final ThemeController _themeController;
  late final bool _ownsTheme;
  late final DesktopWindowController _windowController;
  String? _lastWindowTitle;

  @override
  void initState() {
    super.initState();
    _ownsTheme = widget.themeController == null;
    _themeController = widget.themeController ?? ThemeController();
    _windowController =
        widget.windowController ?? const DesktopWindowController();
  }

  @override
  void dispose() {
    if (_ownsTheme) _themeController.dispose();
    super.dispose();
  }

  void _syncWindowTitle(String title) {
    if (_lastWindowTitle == title) return;
    _lastWindowTitle = title;
    _windowController.setTitle(title);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_themeController, widget.projects]),
      builder: (context, _) {
        final activeProject = widget.projects.activeProject;
        final title = activeProject == null
            ? 'ML Studio'
            : 'ML Studio — ${activeProject.name}';
        _syncWindowTitle(title);

        return MaterialApp(
          title: title,
          debugShowCheckedModeBanner: false,
          themeMode: _themeController.mode,
          theme: MlStudioTheme.makeTheme(false),
          darkTheme: MlStudioTheme.makeTheme(true),
          scrollBehavior: const _DesktopScrollBehavior(),
          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return PalScope(
              pal: MlStudioTheme.palFor(isDark),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: activeProject == null
              ? LauncherWindow(
                  windowController: _windowController,
                  projects: widget.projects,
                  tasks: widget.tasks,
                  models: widget.models,
                  pickDirectory: widget.pickDirectory,
                  themeController: _themeController,
                  initialSettings: widget.projects.activeTab == settingsTab,
                )
              : WorkspaceShell(
                  project: activeProject,
                  projects: widget.projects,
                  tasks: widget.tasks,
                  log: widget.log,
                  pickDirectory: widget.pickDirectory,
                  models: widget.models,
                  pickModelFile: widget.pickModelFile,
                  themeController: _themeController,
                  windowController: _windowController,
                ),
        );
      },
    );
  }
}

class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
