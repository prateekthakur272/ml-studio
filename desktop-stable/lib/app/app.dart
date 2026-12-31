import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/log.dart';
import '../features/evaluations/evaluations_controller.dart';
import '../features/projects/project_editor.dart' show ProjectHostCall;
import '../features/presets/presets_controller.dart';
import '../features/workflows/workflows_controller.dart';
import '../features/notebooks/notebooks_controller.dart';
import '../features/packages/packages_controller.dart';
import '../features/training/training_controller.dart';
import '../features/datasets/datasets_controller.dart';
import '../features/dialogs/app_dialogs.dart';
import '../features/models/model_list.dart';
import '../features/models/models_controller.dart';
import '../features/projects/launcher_window.dart';
import '../features/projects/project_views.dart';
import '../features/projects/projects_controller.dart';
import '../features/tasks/tasks_controller.dart';
import '../theme/theme.dart';
import '../utils/app_config.dart';
import '../utils/issue_report.dart';
import 'commands/app_command.dart';
import 'commands/command_palette.dart';
import 'commands/native_menu_bar.dart';
import 'commands/window_menu_bar.dart';
import '../features/agents/agent_approval_dialog.dart';
import 'app_services.dart';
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
    this.services,
    this.datasets,
    this.evaluations,
    this.training,
    this.notebooks,
    this.packages,
    this.workflows,
    this.presets,
    this.hostCall,
  });

  final PresetsController? presets;
  final ProjectHostCall? hostCall;
  final WorkflowsController? workflows;
  final DatasetsController? datasets;
  final EvaluationsController? evaluations;
  final TrainingController? training;
  final NotebooksController? notebooks;
  final PackagesController? packages;

  final ProjectsController projects;
  final TasksController tasks;
  final LogStore log;
  final DirectoryPicker pickDirectory;
  final ModelsController models;
  final ModelFilePicker pickModelFile;
  final ThemeController? themeController;
  final DesktopWindowController? windowController;

  /// Preferences, updates and link opening. Tests omit it and get inert ones.
  final AppServices? services;

  @override
  State<MlStudioApp> createState() => _MlStudioAppState();
}

class _MlStudioAppState extends State<MlStudioApp> {
  late final ThemeController _themeController;
  late final bool _ownsTheme;
  late final DesktopWindowController _windowController;
  late final AppServices _services;
  Timer? _launchUpdateCheck;
  String? _lastWindowTitle;
  late final VoidCallback _removeBuiltIns;

  /// Commands that exist only in some states (the worker is running, a
  /// project is open), so they are added and removed as that changes.
  final _stateCommands = <String, VoidCallback>{};

  @override
  void initState() {
    super.initState();
    _ownsTheme = widget.themeController == null;
    _themeController = widget.themeController ?? ThemeController();
    _windowController =
        widget.windowController ?? const DesktopWindowController();
    _services = widget.services ?? AppServices.inert();
    _removeBuiltIns = _registerBuiltIns();
    _services.agents?.addListener(_askAboutAgents);
    widget.projects.addListener(_syncStateCommands);
    widget.tasks.addListener(_syncStateCommands);
    _syncStateCommands();
    if (_services.preferences.settings.checkForUpdatesOnLaunch) {
      // Let the window settle first; the check must never slow startup.
      _launchUpdateCheck = Timer(const Duration(seconds: 3), () async {
        final version = await _services.updates.checkOnLaunch();
        if (version != null && mounted) {
          await AppDialogs.updateFrom(_services, version: version);
        }
      });
    }
  }

  @override
  void dispose() {
    _launchUpdateCheck?.cancel();
    _services.agents?.removeListener(_askAboutAgents);
    widget.projects.removeListener(_syncStateCommands);
    widget.tasks.removeListener(_syncStateCommands);
    _removeBuiltIns();
    for (final remove in _stateCommands.values) {
      remove();
    }
    if (_ownsTheme) _themeController.dispose();
    super.dispose();
  }

  /// The agent call the open question is about, if one is open.
  int? _askingAbout;
  var _questionClosing = false;

  /// Questions the person answered whose answer the host has not yet confirmed: they are not asked again.
  final _answeredQuestions = <int>{};

  /// An agent's call that needs the person: one question at a time, over whatever is on screen. A question that was
  /// answered elsewhere or timed out closes by itself.
  void _askAboutAgents() {
    final agents = _services.agents;
    final context = _services.navigatorKey.currentContext;
    if (agents == null || context == null || !mounted) return;
    final waiting = agents.status.pending;
    _answeredQuestions.removeWhere((id) => !waiting.any((r) => r.id == id));
    final open = _askingAbout;
    if (open != null) {
      // Closes the question when it went away without the person (timed out, answered by another window).
      if (!_questionClosing && !waiting.any((r) => r.id == open)) {
        _questionClosing = true;
        Navigator.of(context, rootNavigator: true).maybePop();
      }
      return;
    }
    final unanswered = waiting.where((r) => !_answeredQuestions.contains(r.id));
    if (unanswered.isEmpty) return;
    final request = unanswered.first;
    _askingAbout = request.id;
    _questionClosing = false;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AgentApprovalDialog(
        request: request,
        onAnswer: (decision) {
          _questionClosing = true;
          _answeredQuestions.add(request.id);
          Navigator.of(dialog).pop();
          unawaited(agents.answer(request, decision));
        },
      ),
    ).whenComplete(() {
      _askingAbout = null;
      if (mounted) _askAboutAgents();
    });
  }

  /// Commands that work wherever the user is.
  VoidCallback _registerBuiltIns() {
    final host = _services.commands;
    final data = _services.dataDirectory;
    return host.registerAll({
      Cmd.palette: () {
        final context = _services.navigatorKey.currentContext;
        if (context != null) showCommandPalette(context, host, _paletteExtras);
      },
      Cmd.about: () => AppDialogs.aboutFrom(_services),
      Cmd.developer: () => AppDialogs.developerFrom(_services),
      Cmd.shortcuts: () => AppDialogs.shortcutsFrom(_services),
      Cmd.checkUpdates: () => AppDialogs.updateFrom(_services),
      Cmd.reportIssue: () =>
          unawaited(_services.openUrl(IssueReport.url().toString())),
      Cmd.releaseNotes: () =>
          unawaited(_services.openUrl(AppConfig.releasesUrl)),
      Cmd.themeToggle: () =>
          _themeController.mode = _themeController.mode == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark,
      Cmd.themeSystem: () => _themeController.mode = ThemeMode.system,
      Cmd.themeDark: () => _themeController.mode = ThemeMode.dark,
      Cmd.themeLight: () => _themeController.mode = ThemeMode.light,
      Cmd.quit: () => unawaited(
        ServicesBinding.instance.exitApplication(AppExitType.cancelable),
      ),
      if (data != null) ...{
        Cmd.showDataFolder: () => unawaited(_services.reveal(data.path)),
        Cmd.showLogFile: () =>
            unawaited(_services.reveal(p.join(data.path, 'logs', 'app.log'))),
      },
    });
  }

  /// Recent projects, offered by the palette next to the commands.
  List<PaletteEntry> _paletteExtras() => [
    for (final project in widget.projects.projects)
      PaletteEntry(
        title: 'Open ${project.name}',
        subtitle: project.rootPath,
        category: 'Projects',
        icon: Icons.folder_outlined,
        run: () => unawaited(widget.projects.open(project.id)),
      ),
  ];

  void _syncStateCommands() {
    final host = _services.commands;
    final worker = widget.tasks.worker;
    final state = worker.state;
    void set(String id, bool enabled, VoidCallback run) {
      if (enabled) {
        _stateCommands.putIfAbsent(id, () => host.register(id, run));
      } else {
        _stateCommands.remove(id)?.call();
      }
    }

    set(
      Cmd.workerStart,
      state == WorkerState.stopped || state == WorkerState.failed,
      () => unawaited(worker.start()),
    );
    set(
      Cmd.workerRestart,
      state == WorkerState.ready || state == WorkerState.failed,
      () => unawaited(worker.restart()),
    );
    set(
      Cmd.workerStop,
      state == WorkerState.ready,
      () => unawaited(worker.stop()),
    );
    set(
      Cmd.workerSelfTest,
      state == WorkerState.ready,
      () => unawaited(
        widget.tasks.runSelfTest(projectId: widget.projects.activeProject?.id),
      ),
    );
    set(
      Cmd.projectClose,
      widget.projects.activeProject != null,
      widget.projects.closeActive,
    );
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
          navigatorKey: _services.navigatorKey,
          debugShowCheckedModeBanner: false,
          themeMode: _themeController.mode,
          theme: MlStudioTheme.makeTheme(false),
          darkTheme: MlStudioTheme.makeTheme(true),
          scrollBehavior: const _DesktopScrollBehavior(),
          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final host = _services.commands;
            final body = child ?? const SizedBox.shrink();
            return AppServicesScope(
              services: _services,
              child: NativeMenuBar(
                host: host,
                child: PalScope(
                  pal: MlStudioTheme.palFor(isDark),
                  child: CommandShortcuts(
                    host: host,
                    child: usesInWindowMenus
                        ? Column(
                            children: [
                              WindowMenuBar(
                                host: host,
                                navigatorKey: _services.navigatorKey,
                              ),
                              Expanded(child: body),
                            ],
                          )
                        : body,
                  ),
                ),
              ),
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
                  datasets: widget.datasets,
                  evaluations: widget.evaluations,
                  training: widget.training,
                  notebooks: widget.notebooks,
                  packages: widget.packages,
                  workflows: widget.workflows,
                  presets: widget.presets,
                  hostCall: widget.hostCall,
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
