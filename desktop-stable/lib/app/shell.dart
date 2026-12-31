import 'dart:async' show unawaited;
import 'dart:io' show Directory, File, FileSystemException, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../components/card.dart';
import '../components/buttons.dart';
import '../components/dot_pattern.dart';
import '../components/inspector.dart';
import '../components/layout.dart' show ModalScaffold;
import '../components/modifiers.dart';
import '../components/text.dart';
import '../core/log.dart';
import 'commands/command_palette.dart' show PaletteEntry;
import '../core/storage/preferences.dart';
import '../core/persistence/project_app_files.dart';
import '../core/persistence/project_folder.dart';
import '../features/datasets/dataset_list.dart';
import '../features/datasets/dataset_view.dart';
import '../features/datasets/datasets_controller.dart';
import '../features/evaluations/evaluation_dialog.dart';
import '../features/activity/activity_sources.dart';
import '../features/inspector/help_topics.dart';
import '../features/inspector/item_details.dart';
import '../features/inspector/inspector_tabs.dart';
import '../core/persistence/workspace_state.dart';
import '../features/media/media_models.dart';
import '../features/media/media_viewer.dart';
import '../features/media/media_viewer_controller.dart';
import '../features/playground/model_tool.dart';
import 'workspace_keeper.dart';
import '../features/navigator/jump_bar.dart';
import '../features/navigator/navigator_strip.dart';
import '../features/navigator/runs_navigator.dart';
import '../features/activity/activity_viewer.dart';
import '../features/playground/playground_widgets.dart'
    show DropdownField, Labeled, LineField, NoteBox, NoteKind;
import '../features/presets/preset_view.dart';
import '../features/presets/presets_controller.dart';
import '../features/projects/project_editor.dart';
import '../features/workflows/workflow_models.dart';
import '../features/workflows/workflow_view.dart';
import '../features/workflows/workflows_controller.dart';
import '../features/evaluations/evaluation_list.dart';
import '../features/evaluations/evaluation_view.dart';
import '../features/evaluations/evaluations_controller.dart';
import '../components/context_menu.dart';
import '../components/rename_dialog.dart';
import '../features/projects/explorer_target.dart';
import '../features/projects/sandbox_settings.dart';
import '../features/notebooks/notebook_view.dart';
import '../features/packages/packages_controller.dart';
import '../features/packages/packages_view.dart';
import '../features/notebooks/notebooks_controller.dart';
import '../features/training/training_controller.dart';
import '../features/training/training_dialog.dart';
import '../features/training/training_list.dart';
import '../features/training/training_view.dart';
import '../features/models/import_flow.dart';
import '../features/models/inspector_widgets.dart';
import '../features/models/model_formats.dart';
import '../features/models/model_list.dart';
import '../features/models/model_tab.dart';
import '../features/models/weights_dialog.dart';
import '../features/models/model_view_controller.dart';
import '../features/models/models_controller.dart';
import '../features/models/node_inspector.dart';
import '../features/playground/settings_store.dart';
import '../features/playground/chat_controller.dart';
import '../features/playground/chat_view.dart';
import '../features/playground/playground_backend.dart';
import '../features/playground/playground_controller.dart';
import '../features/playground/playground_view.dart';
import '../features/projects/project_pane.dart';
import '../features/projects/project_views.dart';
import '../features/projects/projects_controller.dart';
import '../features/settings/runtime_view.dart';
import '../features/tasks/task_panel.dart';
import '../features/tasks/tasks_controller.dart';
import '../features/warnings/warnings_pane.dart';
import '../features/packages/env_status.dart';
import '../features/runtime/worker_status.dart';
import '../features/updates/status_bar_extras.dart';
import '../theme/theme.dart';
import 'app_services.dart';
import 'commands/app_command.dart';
import 'window_manager.dart';

const _overviewTab = 'overview';

/// Single-window per-project IDE workspace styled in DevSpace's desktop UI language.
class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.project,
    required this.projects,
    required this.tasks,
    required this.log,
    required this.pickDirectory,
    required this.models,
    required this.pickModelFile,
    required this.themeController,
    required this.windowController,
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

  /// The host, for the project editor's data section.
  final ProjectHostCall? hostCall;
  final WorkflowsController? workflows;
  final DatasetsController? datasets;
  final EvaluationsController? evaluations;
  final TrainingController? training;
  final NotebooksController? notebooks;
  final PackagesController? packages;

  final Project project;
  final ProjectsController projects;
  final TasksController tasks;
  final LogStore log;
  final DirectoryPicker pickDirectory;
  final ModelsController models;
  final ModelFilePicker pickModelFile;
  final ThemeController themeController;
  final DesktopWindowController windowController;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  double _left = 240;
  double _right = 260;
  double _bottom = 220;
  bool _showLeft = true;
  bool _showRight = true;
  bool _showBottom = false;

  final List<String> _openTabs = [_overviewTab];
  String? _activeTab = _overviewTab;

  Project get _project => widget.project;
  ProjectsController get _projects => widget.projects;
  ModelsController get _models => widget.models;
  DatasetsController? get _datasets => widget.datasets;
  EvaluationsController? get _evaluations => widget.evaluations;
  TrainingController? get _training => widget.training;
  NotebooksController? get _notebooks => widget.notebooks;
  PackagesController? get _packages => widget.packages;
  WorkflowsController? get _workflows => widget.workflows;
  PresetsController? get _presets => widget.presets;
  bool get _isMacDesktop => !kIsWeb && Platform.isMacOS;

  late final Preferences _prefs;

  /// How this project was left, kept in the app's own folder (never in the project).
  late WorkspaceKeeper _keeper;
  ProjectSection _section = ProjectSection.general;
  final _watched = <String>{};
  bool _restoring = true;
  VoidCallback? _removeCommands;
  VoidCallback? _removeItems;
  VoidCallback? _removePlayground;
  String? _playgroundCommandFor;

  /// One controller per open Playground tab, by artifact id.
  final Map<String, PlaygroundController> _playgrounds = {};

  /// Language models chat instead; the tab id is the same.
  final Map<String, ChatController> _chats = {};

  /// The picture viewers that are open, by their tab.
  final Map<String, MediaViewerController> _media = {};

  @override
  void initState() {
    super.initState();
    // The services the user uses run on this project's own Python.
    widget.tasks.worker.project = widget.project.rootPath;
    // Opening a project brings the runtime up if it is idle or failed earlier (the status bar shows how it goes).
    unawaited(widget.tasks.worker.start());
    _prefs = AppServices.of(context).preferences;
    _keeper = WorkspaceKeeper(widget.project.rootPath);
    final saved = _prefs.state;
    _left = saved.leftWidth;
    _right = saved.rightWidth;
    _bottom = saved.bottomHeight;
    _showLeft = saved.showLeft;
    _showRight = saved.showRight;
    _showBottom = saved.showBottom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_restoreTabs());
    });
    _removeCommands = AppServices.of(context).commands.registerAll({
      Cmd.settings: () => _showTab(settingsTab),
      Cmd.modelImport: _importModel,
      Cmd.datasetAdd: _addDataset,
      Cmd.evaluationNew: () => _newEvaluation(),
      Cmd.trainingNew: () => _newTraining(),
      Cmd.notebookNew: _newNotebook,
      Cmd.packagesOpen: _openPackages,
      Cmd.notebookRename: () {
        final path = _notebookPath(_activeTab);
        if (path != null) _renameNotebook(path);
      },
      Cmd.toggleExplorer: () => setState(() => _showLeft = !_showLeft),
      Cmd.toggleInspector: _toggleInspector,
      Cmd.toggleWarnings: _showIssues,
      Cmd.togglePanel: () => setState(() => _showBottom = !_showBottom),
      Cmd.tabClose: () {
        final tab = _activeTab;
        if (tab != null && tab != _overviewTab) _closeTab(tab);
      },
      Cmd.tabCloseOthers: () {
        for (final tab in [..._openTabs]) {
          if (tab != _activeTab && tab != _overviewTab) _closeTab(tab);
        }
      },
      Cmd.tabNext: () => _cycleTab(1),
      Cmd.tabPrevious: () => _cycleTab(-1),
      Cmd.goBack: () => _walk(-1),
      Cmd.goForward: () => _walk(1),
      Cmd.showProject: () => _showNavigator(NavigatorTab.project),
      Cmd.showRuns: () => _showNavigator(NavigatorTab.runs),
      Cmd.projectOverview: () => _showTab(_overviewTab),
      Cmd.projectSettings: () => _showTab(projectEditorTab),
      Cmd.projectReveal: () =>
          unawaited(AppServices.of(context).reveal(_project.rootPath)),
      Cmd.projectCopyPath: () =>
          unawaited(Clipboard.setData(ClipboardData(text: _project.rootPath))),
      if (_workflows != null) Cmd.workflowNew: _newWorkflow,
      if (_presets != null) Cmd.presetNew: _newPreset,
    });
    _removeItems = AppServices.of(context).commands
        .addPaletteSource(_paletteItems);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.tasks.load(projectId: _project.id);
        _models.load(_project.id);
        _datasets?.load(_project.id);
        _evaluations?.load(_project.id);
        _training?.load(_project.id);
        _workflows?.load(_project.id);
        _presets?.load(_project.id);
      }
    });
  }

  /// Remembers panel sizes and visibility. Called on every build; it only
  /// writes when something differs from what is already stored, and the store
  /// itself waits for dragging to pause.
  void _rememberLayout() {
    UiState apply(UiState s) => s.copyWith(
      leftWidth: _left.clamp(UiState.leftRange.$1, UiState.leftRange.$2),
      rightWidth: _right.clamp(UiState.rightRange.$1, UiState.rightRange.$2),
      bottomHeight: _bottom.clamp(
        UiState.bottomRange.$1,
        UiState.bottomRange.$2,
      ),
      showLeft: _showLeft,
      showRight: _showRight,
      showBottom: _showBottom,
    );
    if (apply(_prefs.state) == _prefs.state) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _prefs.updateState(apply);
    });
  }

  @override
  void dispose() {
    _tabScroll.dispose();
    _removeItems?.call();
    _keeper.dispose();
    _disposeMedia();
    _removeCommands?.call();
    _removePlayground?.call();
    _disposePlaygrounds();
    super.dispose();
  }

  @override
  void didUpdateWidget(WorkspaceShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    widget.tasks.worker.project = widget.project.rootPath;
    if (oldWidget.project.id != widget.project.id) {
      _keeper.dispose();
      _keeper = WorkspaceKeeper(widget.project.rootPath);
      _watched.clear();
      _watchedDatasets.clear();
      _disposeMedia();
      _restoring = true;
      _navigatorTab = NavigatorTab.project;
      _inspectorTab = InspectorTab.details;
      _section = ProjectSection.general;
      _disposePlaygrounds();
      _openTabs
        ..clear()
        ..add(_overviewTab);
      _activeTab = _overviewTab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_restoreTabs());
          widget.tasks.load(projectId: _project.id);
          _models.load(_project.id);
          _datasets?.load(_project.id);
          _evaluations?.load(_project.id);
          _training?.load(_project.id);
          _workflows?.load(_project.id);
          _presets?.load(_project.id);
        }
      });
    }
  }

  /// The artifact shown by a tab, if it is a model tab.
  String? _artifactId(String? tab) =>
      tab != null && tab.startsWith(modelTabPrefix)
      ? tab.substring(modelTabPrefix.length)
      : null;

  /// The artifact shown by a playground tab, if it is one.
  String? _playgroundId(String? tab) => ModelTool.of(tab)?.$2;

  /// Which panel a model tool tab is (Playground, Benchmark or Compare).
  ModelTool? _toolOf(String? tab) => ModelTool.of(tab)?.$1;

  /// The dataset shown by a tab, if it is a dataset tab.
  String? _datasetId(String? tab) =>
      tab != null && tab.startsWith(datasetTabPrefix)
      ? tab.substring(datasetTabPrefix.length)
      : null;

  /// The completed run a tab shows, if it shows one.
  EvaluationRun? _run(String tab) => tab.startsWith(runTabPrefix)
      ? _evaluations?.entry(tab.substring(runTabPrefix.length))
      : null;

  /// The training run a tab shows, if it shows one.
  TrainingRun? _trainingRun(String tab) => tab.startsWith(trainingTabPrefix)
      ? _training?.entry(tab.substring(trainingTabPrefix.length))
      : null;

  /// The runs a comparison tab shows; fewer than were chosen if some are gone.
  List<EvaluationRun> _compared(String tab) => [
    if (tab.startsWith(compareTabPrefix))
      for (final id in tab.substring(compareTabPrefix.length).split(','))
        ?_evaluations?.entry(id),
  ];

  void _disposeMedia() {
    for (final controller in _media.values) {
      controller.dispose();
    }
    _media.clear();
  }

  /// Opens a picture in a viewer of its own. A picture already open is shown again, not opened twice; another picture
  /// opens another tab.
  void _openMedia(MediaPicture picture) {
    final tab = '$mediaTabPrefix${picture.key}';
    _media.putIfAbsent(tab, () => MediaViewerController(picture));
    _showTab(tab);
  }

  void _disposePlaygrounds() {
    for (final controller in _playgrounds.values) {
      controller.dispose();
    }
    _playgrounds.clear();
    for (final controller in _chats.values) {
      controller.dispose();
    }
    _chats.clear();
  }

  /// Opens (or focuses) the playground tab of a model.
  void _openPlayground(String artifactId) =>
      _openTool(ModelTool.playground, artifactId);

  /// Opens one of a model's panels (Playground, Benchmark or Compare). They are editors of their own, over the one
  /// input kept for the model. A language model only chats, so it has the Playground alone.
  void _openTool(ModelTool tool, String artifactId) {
    final entry = _models.entry(artifactId);
    if (entry == null) return;
    final artifact = entry.$1;
    if (formatById(artifact.format)?.canRun != true) return;
    if (artifact.format == 'gguf' && tool != ModelTool.playground) return;
    _ensurePlayground(artifactId, saved: _keeper.state.playgrounds[artifactId]);
    _showTab(tool.tab(artifactId));
  }

  /// Makes the controller of a model's playground (or chat, for a language model), if there is none yet.
  void _ensurePlayground(String artifactId, {PlaygroundSaved? saved}) {
    final entry = _models.entry(artifactId);
    if (entry == null) return;
    final artifact = entry.$1;
    if (artifact.format == 'gguf') {
      _chats.putIfAbsent(
        artifactId,
        () => ChatController(
          backend: RuntimeChatBackend(widget.tasks.worker),
          modelPath: Uri.parse(artifact.uri).toFilePath(),
          modelName: artifact.displayName,
          log: widget.log,
        ),
      );
    } else {
      _playgrounds.putIfAbsent(artifactId, () {
        final controller = PlaygroundController(
          backend: RuntimeBackend(widget.tasks.worker),
          modelPath: Uri.parse(artifact.uri).toFilePath(),
          modelName: artifact.displayName,
          log: widget.log,
          // What was set for this model comes back, from the app's folder for this project.
          settings: FileSettingsStore(
            ProjectAppFiles.file(_project.rootPath, 'playground.json').path,
          ),
          settingsKey: artifactId,
          saved: saved,
          siblingModels: () => [
            for (final (a, _)
                in _models.modelsOf(_project.id) ?? const <ModelEntry>[])
              if (a.id != artifactId && a.format == 'onnx')
                (name: a.displayName, path: Uri.parse(a.uri).toFilePath()),
          ],
        );
        controller.addListener(_remember);
        return controller;
      });
    }
  }

  /// Keeps the "Open in Playground", "Open Benchmark" and "Open Compare" commands registered exactly while a model or
  /// one of its panels is the active tab.
  void _syncPlaygroundCommand() {
    var target = _artifactId(_activeTab) ?? _playgroundId(_activeTab);
    final artifact = target == null ? null : _models.entry(target)?.$1;
    if (artifact != null && _models.playgroundBlocked(artifact) != null) {
      target = null;
    }
    if (target == _playgroundCommandFor) return;
    _playgroundCommandFor = target;
    _removePlayground?.call();
    final id = target;
    final gguf = artifact?.format == 'gguf';
    _removePlayground = id == null
        ? null
        : AppServices.of(context).commands.registerAll({
            Cmd.playgroundOpen: () => _openTool(ModelTool.playground, id),
            if (!gguf) ...{
              Cmd.benchmarkOpen: () => _openTool(ModelTool.benchmark, id),
              Cmd.compareOpen: () => _openTool(ModelTool.compare, id),
            },
          });
  }

  String _title(String tab) {
    if (tab == _overviewTab) return 'Overview';
    if (tab == settingsTab) return 'Settings';
    if (tab == projectEditorTab) return _project.name;
    if (_run(tab) case final run?) return 'Run: ${run.modelName}';
    if (_trainingRun(tab) case final run?) return 'Training: ${run.name}';
    if (tab.startsWith(packagesTabPrefix)) return 'Environment';
    if (_workflowName(tab) case final name?) return 'Workflow: $name';
    if (_presetOf(tab) case final preset?) return 'Preset: ${preset.$2}';
    if (_notebookPath(tab) case final path?) return p.basename(path);
    if (tab.startsWith(compareTabPrefix)) return 'Compare runs';
    if (_datasetId(tab) case final id?) {
      return _datasets?.entry(id)?.name ?? '';
    }
    if (tab.startsWith(mediaTabPrefix)) {
      return _media[tab]?.source.title ?? 'Picture';
    }
    if (ModelTool.of(tab) case (final tool, final model)) {
      final name = _models.entry(model)?.$1.displayName ?? '';
      return '${tool.label}: $name';
    }
    final artifact = _artifactId(tab);
    return artifact == null
        ? _project.name
        : _models.entry(artifact)?.$1.displayName ?? '';
  }

  void _showTab(String tab) {
    setState(() {
      if (!_openTabs.contains(tab)) _openTabs.add(tab);
      _activeTab = tab;
      // The editors you have been in, for the jump bar's back and forward; going back is not a new place.
      if (!_walking && (_history.isEmpty || _history[_historyAt] != tab)) {
        _history.removeRange(_historyAt + 1, _history.length);
        _history.add(tab);
        if (_history.length > 100) _history.removeAt(0);
        _historyAt = _history.length - 1;
      }
    });
    _remember();
  }

  // The Overview is where a project opens, so it is where the history starts.
  final _history = <String>[_overviewTab];
  int _historyAt = 0;
  bool _walking = false;

  /// The nearest earlier (or later) editor in the history that is still open.
  int? _step(int direction) {
    for (
      var i = _historyAt + direction;
      i >= 0 && i < _history.length;
      i += direction
    ) {
      if (_openTabs.contains(_history[i])) return i;
    }
    return null;
  }

  void _walk(int direction) {
    final to = _step(direction);
    if (to == null) return;
    _walking = true;
    _historyAt = to;
    _showTab(_history[to]);
    _walking = false;
  }

  /// Whether a tab can be opened again on its own: its content is named by the tab id and checked when restored.
  bool _restorable(String tab) =>
      tab == _overviewTab ||
      tab == projectEditorTab ||
      tab.startsWith(modelTabPrefix) ||
      ModelTool.of(tab) != null ||
      tab.startsWith(packagesTabPrefix) ||
      tab.startsWith(workflowTabPrefix) ||
      tab.startsWith(presetTabPrefix) ||
      tab.startsWith(notebookTabPrefix) ||
      tab.startsWith(datasetTabPrefix);

  /// Keeps how the project is left (open editors, navigator, graph zooms…) in the app's own state for this project,
  /// by its folder; the next time it is opened it comes back. Called after every change; the store waits a moment
  /// and writes only what differs.
  void _remember() {
    if (_restoring) return;
    final tabs = [
      for (final tab in _openTabs)
        if (_restorable(tab)) tab,
    ];
    final models = {..._keeper.state.models};
    final playgrounds = {..._keeper.state.playgrounds};
    final datasets = {..._keeper.state.datasets};
    for (final tab in _openTabs) {
      if (_datasetId(tab) case final id?) {
        if (_datasets?.view(id) case final view?) {
          _watchDataset(id, view);
          datasets[id] = view.snapshot();
        }
      }
      final id = _artifactId(tab);
      final entry = id == null ? null : _models.entry(id);
      final viewer = id == null ? null : _models.viewerOf(id);
      if (id != null && entry != null && viewer != null) {
        _watchViewer(id, viewer);
        final path = Uri.parse(entry.$1.uri).toFilePath();
        final snapshot = viewer.snapshot(fileSignature(path));
        if (snapshot != null) models[id] = snapshot;
      }
    }
    for (final e in _playgrounds.entries) {
      if (e.value.signature != null) playgrounds[e.key] = e.value.snapshot();
    }
    _keeper.update(
      (s) => s.copyWith(
        openTabs: tabs,
        activeTab: () => tabs.contains(_activeTab) ? _activeTab : null,
        navigator: _navigatorTab.name,
        inspector: _inspectorTab.name,
        section: _section.name,
        models: models,
        playgrounds: playgrounds,
        datasets: datasets,
      ),
    );
  }

  /// Opens a dataset's view as it was left, and keeps it as it changes.
  void _openDataset(Dataset dataset, {DatasetSaved? saved}) {
    final view = _datasets!.open(
      dataset,
      saved: saved ?? _keeper.state.datasets[dataset.id],
    );
    _watchDataset(dataset.id, view);
    _remember();
  }

  final _watchedDatasets = <String>{};

  void _watchDataset(String id, DatasetViewController view) {
    if (_watchedDatasets.add(id)) view.addListener(_remember);
  }

  /// A model's graph is saved as it is zoomed, panned and selected.
  void _watchViewer(String id, ModelViewController viewer) {
    if (!_watched.add(id)) return;
    viewer.viewport.addListener(_remember);
    viewer.addListener(_remember);
  }

  /// Opens again what the project had open, the parts that are still there, and puts the navigator, inspector and
  /// graph views back. Projects that were last used by an earlier build, which remembered only model tabs in the app's
  /// preferences, are carried over once.
  Future<void> _restoreTabs() async {
    final restoredFor = _keeper;
    var saved = _keeper.saved;
    if (saved == null) {
      final old = _prefs.state.tabs[_project.rootPath];
      if (old != null) {
        saved = WorkspaceState(openTabs: old.open, activeTab: old.active);
        _prefs.updateState((s) {
          final next = {...s.tabs}..remove(_project.rootPath);
          return s.copyWith(tabs: next);
        });
      }
    }
    if (saved == null) {
      _restoring = false;
      return;
    }
    final state = saved;
    setState(() {
      _navigatorTab =
          NavigatorTab.values.asNameMap()[state.navigator] ??
          NavigatorTab.project;
      _inspectorTab =
          InspectorTab.values.asNameMap()[state.inspector] ??
          InspectorTab.details;
      _section =
          ProjectSection.values.asNameMap()[state.section] ??
          ProjectSection.general;
    });
    final id = _project.id;
    await Future.wait([
      _models.load(id),
      if (_datasets != null) _datasets!.load(id),
      if (_workflows != null) _workflows!.load(id),
      if (_presets != null) _presets!.load(id),
    ]);
    if (!mounted || !identical(restoredFor, _keeper)) return;
    for (final tab in state.openTabs) {
      if (_openTabs.contains(tab) || !_canRestore(tab)) continue;
      _reopen(tab, state);
      setState(() => _openTabs.add(tab));
    }
    final active = state.activeTab;
    setState(() {
      if (active != null && _openTabs.contains(active)) _activeTab = active;
    });
    _restoring = false;
    _remember();
  }

  /// Whether what a saved tab shows is still in the project.
  bool _canRestore(String tab) {
    if (tab == _overviewTab || tab == projectEditorTab) return true;
    // A project's packages tab is named by the project: an old name (from before ids were paths) is not it.
    if (tab.startsWith(packagesTabPrefix)) {
      return _packages != null && tab == '$packagesTabPrefix${_project.id}';
    }
    if (_artifactId(tab) case final model?) {
      final entry = _models.entry(model);
      return entry != null && entry.$1.availabilityStatus != 'missing';
    }
    if (_playgroundId(tab) case final model?) {
      final entry = _models.entry(model);
      return entry != null &&
          entry.$1.availabilityStatus != 'missing' &&
          formatById(entry.$1.format)?.canRun == true &&
          entry.$1.format != 'gguf';
    }
    if (_datasetId(tab) case final dataset?) {
      return _datasets?.entry(dataset) != null;
    }
    if (_workflowName(tab) case final name?) {
      return _workflows?.workflowsOf(_project.id).any((w) => w.name == name) ??
          false;
    }
    if (_presetOf(tab) != null) {
      return _presets?.presetsOf(_project.id).any((x) => x.tab == tab) ?? false;
    }
    if (_notebookPath(tab) case final path?) {
      return _notebooks != null && File(path).existsSync();
    }
    return false;
  }

  /// Gives a restored tab what it needs to show: its viewer or controller.
  void _reopen(String tab, WorkspaceState state) {
    if (_artifactId(tab) case final id?) {
      _models.open(_models.entry(id)!.$1, saved: state.models[id]);
    } else if (_playgroundId(tab) case final id?) {
      _ensurePlayground(id, saved: state.playgrounds[id]);
    } else if (_datasetId(tab) case final id?) {
      _openDataset(_datasets!.entry(id)!, saved: state.datasets[id]);
    }
  }

  void _toggleInspector() => setState(() => _showRight = !_showRight);

  /// The project's issues are a navigator of the left pane; this opens it.
  void _showIssues() => _showNavigator(NavigatorTab.issues);

  void _showNavigator(NavigatorTab navigator) {
    setState(() {
      _navigatorTab = navigator;
      _showLeft = true;
    });
    _remember();
  }

  void _cycleTab(int step) {
    final active = _activeTab;
    if (_openTabs.isEmpty || active == null) return;
    final at = _openTabs.indexOf(active);
    _showTab(_openTabs[(at + step) % _openTabs.length]);
  }

  /// The open project's own things, offered by the command palette.
  List<PaletteEntry> _paletteItems() {
    final id = _project.id;
    PaletteEntry item(
      String title,
      String category,
      IconData icon,
      VoidCallback run, [
      String subtitle = '',
    ]) => PaletteEntry(
      title: title,
      category: category,
      icon: icon,
      run: run,
      subtitle: subtitle,
    );
    return [
      for (final (artifact, _) in _models.modelsOf(id) ?? const <ModelEntry>[])
        item(artifact.displayName, 'Models', Icons.account_tree_rounded, () {
          _models.open(artifact, saved: _keeper.state.models[artifact.id]);
          _showTab('$modelTabPrefix${artifact.id}');
        }),
      for (final dataset in _datasets?.datasetsOf(id) ?? const <Dataset>[])
        item(dataset.name, 'Datasets', Icons.dataset_outlined, () {
          _openDataset(dataset);
          _showTab('$datasetTabPrefix${dataset.id}');
        }, dataset.path),
      for (final run in _training?.runsOf(id) ?? const <TrainingRun>[])
        item(
          'Training: ${run.name}',
          'Experiments',
          Icons.model_training_rounded,
          () => _showTab('$trainingTabPrefix${run.id}'),
          '${run.datasetName} · ${run.status}',
        ),
      for (final run in _evaluations?.runsOf(id) ?? const <EvaluationRun>[])
        item(
          'Evaluation: ${run.modelName}',
          'Experiments',
          Icons.bar_chart_rounded,
          () => _showTab('$runTabPrefix${run.id}'),
          '${run.datasetName} · ${run.status}',
        ),
      for (final workflow in _workflows?.workflowsOf(id) ?? const [])
        item(
          workflow.name,
          'Automations',
          Icons.account_tree_outlined,
          () => _showTab('$workflowTabPrefix${workflow.name}'),
          'Workflow',
        ),
      for (final preset in _presets?.presetsOf(id) ?? const <Preset>[])
        item(
          preset.name,
          'Automations',
          Icons.tune_rounded,
          () => _showTab(preset.tab),
          'Preset',
        ),
      if (_notebooks != null)
        for (final path in _notebookFiles())
          item(
            p.basenameWithoutExtension(path),
            'Notebooks',
            Icons.menu_book_outlined,
            () => _showTab('$notebookTabPrefix$path'),
          ),
    ];
  }

  List<String> _notebookFiles() {
    final folder = Directory(p.join(_project.rootPath, 'notebooks'));
    try {
      if (!folder.existsSync()) return const [];
      return [
        for (final entity in folder.listSync(followLinks: false))
          if (entity is File && entity.path.toLowerCase().endsWith('.ipynb'))
            entity.path,
      ]..sort();
    } on FileSystemException {
      return const [];
    }
  }

  ProjectWarningsSnapshot _warningsSnapshot() =>
      ProjectWarningsSnapshot.collect(
        project: _project,
        models: _models,
        tasks: widget.tasks,
        log: widget.log,
        activeArtifactId: _artifactId(_activeTab),
      );

  /// A dot on a tab for a run that is going or has failed: the run's own tab, or a workflow's that is running.
  Color? _tabStatus(Pal p, String tab) {
    final status = _trainingRun(tab)?.status ?? _run(tab)?.status;
    if (status == 'running') return p.accent;
    if (status == 'failed') return p.err;
    if (_workflowName(tab) case final name?) {
      final running =
          _workflows
              ?.runningOf(_project.id)
              .any((r) => r.workflowName == name) ??
          false;
      if (running) return p.accent;
    }
    return null;
  }

  final _tabScroll = ScrollController();
  final _tabKeys = <String, GlobalKey>{};
  String? _revealed;

  /// Scrolls the strip so the chosen tab is in view, once, when the chosen tab changes.
  void _revealActiveTab(String? active) {
    _tabKeys.removeWhere((tab, _) => !_openTabs.contains(tab));
    if (active == null || active == _revealed) return;
    _revealed = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _tabKeys[active]?.currentContext;
      if (!mounted || at == null) return;
      Scrollable.ensureVisible(
        at,
        alignment: 0.5,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// What a tab's right-click offers. The Overview stays open.
  void _tabMenu(BuildContext context, String tab, Offset at) {
    final others = [
      for (final t in _openTabs)
        if (t != tab && t != _overviewTab) t,
    ];
    final toTheRight = [
      for (final t in _openTabs.skip(_openTabs.indexOf(tab) + 1))
        if (t != _overviewTab) t,
    ];
    showContextMenu(context, at, [
      MenuAction(
        'Close',
        Icons.close_rounded,
        tab == _overviewTab ? null : () => _closeTab(tab),
        note: tab == _overviewTab ? 'The Overview stays open' : null,
      ),
      MenuAction(
        'Close others',
        Icons.close_rounded,
        others.isEmpty
            ? null
            : () {
                for (final t in others) {
                  _closeTab(t);
                }
              },
      ),
      MenuAction(
        'Close to the right',
        Icons.close_rounded,
        toTheRight.isEmpty
            ? null
            : () {
                for (final t in toTheRight) {
                  _closeTab(t);
                }
              },
      ),
    ]);
  }

  void _closeTab(String tab) {
    _media.remove(tab)?.dispose();
    if (_notebookPath(tab) case final path?) _notebooks?.close(path);
    final artifact = _artifactId(tab);
    if (artifact != null) _models.closeViewer(artifact);
    if (_datasetId(tab) case final id?) {
      _datasets?.closeView(id);
      _watchedDatasets.remove(id);
    }
    // A model's panels go with the model; the input they share goes when the last of them closes.
    final modelId = artifact ?? _playgroundId(tab);
    final closing = {
      tab,
      if (artifact != null)
        for (final t in ModelTool.values) t.tab(artifact),
    };
    if (modelId != null &&
        !_openTabs.any(
          (t) => !closing.contains(t) && _playgroundId(t) == modelId,
        )) {
      _playgrounds.remove(modelId)?.dispose();
      _chats.remove(modelId)?.dispose();
      _watched.remove(modelId);
    }
    setState(() {
      final index = _openTabs.indexOf(tab);
      final wasActive = closing.contains(_activeTab);
      _openTabs.removeWhere(closing.contains);
      if (wasActive) {
        _activeTab = _openTabs.isEmpty
            ? null
            : _openTabs[index.clamp(0, _openTabs.length - 1)];
      }
    });
    _remember();
  }

  /// Adds a dataset: a folder, or a COCO or CSV file.
  Future<void> _addDataset() async {
    final datasets = _datasets;
    if (datasets == null) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Add a dataset',
        width: 460,
        onClose: () => Navigator.pop(context),
        actions: [Btn(label: 'Cancel', onClick: () => Navigator.pop(context))],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const T(
              'Its files are only read. COCO, YOLO, Pascal VOC, a folder per '
              'class, or a CSV.',
              size: 12.5,
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            Btn(
              key: const ValueKey('add-dataset-folder'),
              label: 'Choose a folder…',
              icon: Icons.folder_open_outlined,
              primary: true,
              onClick: () => Navigator.pop(context, 'folder'),
            ),
            const SizedBox(height: 8),
            Btn(
              key: const ValueKey('add-dataset-file'),
              label: 'Choose a COCO or CSV file…',
              icon: Icons.description_outlined,
              outlined: true,
              onClick: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );
    final path = switch (choice) {
      'folder' => await datasets.pickFolder(),
      'file' => await datasets.pickFile(),
      _ => null,
    };
    if (path != null) await datasets.add(_project, path);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: title,
        width: 440,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Keep', onClick: () => Navigator.pop(context, false)),
          Btn(
            key: const ValueKey('confirm-action'),
            label: action,
            danger: true,
            primary: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: T(message, size: 12.5, maxLines: 5),
      ),
    );
    return yes == true;
  }

  String get _revealLabel => Platform.isMacOS
      ? 'Reveal in Finder'
      : Platform.isWindows
      ? 'Show in Explorer'
      : 'Show in file manager';

  /// What a right click on a row of the side pane offers.
  List<MenuAction?> _explorerMenu(ExplorerTarget target) {
    final services = AppServices.of(context);
    MenuAction reveal(String path) => MenuAction(
      _revealLabel,
      Icons.folder_open_rounded,
      () => services.reveal(path),
    );
    MenuAction copy(String label, String text) => MenuAction(
      label,
      Icons.content_copy_rounded,
      () => services.copyText(text),
    );
    final root = _project.rootPath;
    final hasDatasets = _datasets?.datasetsOf(_project.id)?.isNotEmpty ?? false;
    final hasModels = _models.modelsOf(_project.id)?.isNotEmpty ?? false;
    final canImport =
        _models.canImport && !_models.importing.contains(_project.id);
    final workerUp = _models.backend.ready;
    final importNote = workerUp ? 'busy importing' : 'start the worker';

    switch (target) {
      case OverviewTarget():
        return [
          MenuAction(
            'Open Overview',
            Icons.dashboard_outlined,
            () => _showTab(_overviewTab),
          ),
        ];
      case WorkflowTarget(:final name):
        final workflows = _workflows;
        return [
          MenuAction(
            'Open',
            Icons.account_tree_outlined,
            () => _showTab('$workflowTabPrefix$name'),
          ),
          MenuAction(
            'Run',
            Icons.play_arrow_rounded,
            workflows == null
                ? null
                : () async {
                    final problem = await workflows.start(_project.id, name);
                    if (problem != null && mounted) {
                      _showTab('$workflowTabPrefix$name');
                    }
                  },
          ),
          menuDivider,
          reveal(p.join(root, 'workflows', '$name.json')),
        ];
      case PresetTarget(:final kind, :final name):
        return [
          MenuAction(
            'Open',
            Icons.tune_rounded,
            () => _showTab('$presetTabPrefix$kind/$name'),
          ),
          menuDivider,
          reveal(p.join(root, 'workflows', 'presets', kind, '$name.json')),
        ];
      case EnvironmentTarget():
        return [
          MenuAction(
            'Open Environment',
            Icons.inventory_2_outlined,
            _packages == null ? null : _openPackages,
          ),
        ];
      case ProjectTarget():
        return [
          MenuAction(
            'Open Overview',
            Icons.dashboard_outlined,
            () => _showTab(_overviewTab),
          ),
          MenuAction(
            'Rename project…',
            Icons.drive_file_rename_outline_rounded,
            _renameProject,
          ),
          if (_packages != null)
            MenuAction(
              'Environment…',
              Icons.inventory_2_outlined,
              _openPackages,
            ),
          menuDivider,
          MenuAction(
            'Import model…',
            Icons.file_open_outlined,
            canImport ? _importModel : null,
            note: importNote,
          ),
          if (_datasets != null)
            MenuAction('Add dataset…', Icons.dataset_outlined, _addDataset),
          if (_notebooks != null)
            MenuAction('New notebook', Icons.menu_book_outlined, _newNotebook),
          if (_training != null)
            MenuAction(
              'New training run…',
              Icons.model_training_rounded,
              hasDatasets ? () => _newTraining() : null,
              note: 'needs a dataset',
            ),
          if (_evaluations != null)
            MenuAction(
              'New evaluation…',
              Icons.bar_chart_rounded,
              hasModels && hasDatasets ? () => _newEvaluation() : null,
              note: hasModels ? 'needs a dataset' : 'needs a model',
            ),
          menuDivider,
          reveal(root),
          copy('Copy path', root),
        ];
      case GroupTarget(:final kind):
        return switch (kind) {
          'models' => [
            MenuAction(
              'Import model…',
              Icons.file_open_outlined,
              canImport ? _importModel : null,
              note: importNote,
            ),
          ],
          'data' => [
            MenuAction('Add dataset…', Icons.dataset_outlined, _addDataset),
          ],
          'experiments' => [
            MenuAction(
              'New training run…',
              Icons.model_training_rounded,
              hasDatasets && _training != null ? () => _newTraining() : null,
              note: 'needs a dataset',
            ),
            MenuAction(
              'New evaluation…',
              Icons.bar_chart_rounded,
              hasModels && hasDatasets ? () => _newEvaluation() : null,
              note: hasModels ? 'needs a dataset' : 'needs a model',
            ),
          ],
          'automations' => [
            MenuAction(
              'New workflow…',
              Icons.account_tree_outlined,
              _workflows == null ? null : _newWorkflow,
            ),
            MenuAction(
              'New preset…',
              Icons.tune_rounded,
              _presets == null ? null : _newPreset,
            ),
          ],
          'notebooks' => [
            MenuAction('New notebook', Icons.menu_book_outlined, _newNotebook),
          ],
          _ => const [],
        };
      case ModelTarget(:final artifact):
        final path = Uri.parse(artifact.uri).toFilePath();
        final blocked = _models.playgroundBlocked(artifact);
        return [
          MenuAction('Open', Icons.account_tree_rounded, () {
            _models.open(artifact);
            _showTab('$modelTabPrefix${artifact.id}');
          }),
          // Why it cannot be (a model that cannot run here, no worker) is on
          // the overview's Playground button; here it is just greyed out.
          MenuAction(
            'Open in Playground',
            Icons.play_arrow_rounded,
            blocked == null ? () => _openPlayground(artifact.id) : null,
            note: workerUp ? 'not for this model' : 'start the worker',
          ),
          if (artifact.format != 'gguf') ...[
            MenuAction(
              'Open Benchmark',
              Icons.speed_rounded,
              blocked == null
                  ? () => _openTool(ModelTool.benchmark, artifact.id)
                  : null,
              note: workerUp ? 'not for this model' : 'start the worker',
            ),
            MenuAction(
              'Open Compare',
              Icons.compare_arrows_rounded,
              blocked == null
                  ? () => _openTool(ModelTool.compare, artifact.id)
                  : null,
              note: workerUp ? 'not for this model' : 'start the worker',
            ),
          ],
          MenuAction(
            'Rename…',
            Icons.drive_file_rename_outline_rounded,
            () => _renameModel(artifact),
          ),
          if (_evaluations != null)
            MenuAction(
              'Evaluate on a dataset…',
              Icons.bar_chart_rounded,
              hasDatasets ? () => _newEvaluation(modelId: artifact.id) : null,
              note: 'needs a dataset',
            ),
          menuDivider,
          reveal(path),
          copy('Copy path', path),
          menuDivider,
          MenuAction('Remove from project…', Icons.link_off_rounded, () async {
            final yes = await _confirm(
              title: 'Remove ${artifact.displayName}?',
              message: 'Only the reference is removed. No file is deleted.',
              action: 'Remove',
            );
            if (!yes) return;
            _closeTab('$modelTabPrefix${artifact.id}');
            await _models.remove(_project.id, artifact.id);
          }, danger: true),
        ];
      case DatasetTarget(:final dataset):
        return [
          MenuAction('Open', Icons.table_chart_outlined, () {
            _openDataset(dataset);
            _showTab('$datasetTabPrefix${dataset.id}');
          }),
          if (_training != null && dataset.task == 'classification')
            MenuAction(
              'Train a model on it…',
              Icons.model_training_rounded,
              () => _newTraining(datasetId: dataset.id),
            ),
          if (_evaluations != null)
            MenuAction(
              'Evaluate a model on it…',
              Icons.bar_chart_rounded,
              hasModels ? () => _newEvaluation(datasetId: dataset.id) : null,
              note: 'needs a model',
            ),
          menuDivider,
          reveal(dataset.path),
          copy('Copy path', dataset.path),
          menuDivider,
          MenuAction('Remove from project…', Icons.link_off_rounded, () async {
            final yes = await _confirm(
              title: 'Remove ${dataset.name}?',
              message:
                  'Only the reference is removed. The dataset’s files are '
                  'not touched.',
              action: 'Remove',
            );
            if (!yes) return;
            _closeTab('$datasetTabPrefix${dataset.id}');
            await _datasets?.remove(_project.id, dataset.id);
          }, danger: true),
        ];
      case TrainingTarget(:final run):
        final training = _training;
        final settings = TrainingController.settingsOf(run);
        return [
          MenuAction(
            'Open',
            Icons.model_training_rounded,
            () => _showTab('$trainingTabPrefix${run.id}'),
          ),
          if (run.status == 'running')
            MenuAction(
              'Stop',
              Icons.stop_rounded,
              training == null ? null : () => training.cancel(run.id),
            ),
          if (run.resumable)
            MenuAction(
              'Resume',
              Icons.play_arrow_rounded,
              training != null && training.canResume(run)
                  ? () => training.resume(_project, run)
                  : null,
              note: workerUp ? 'dataset is gone' : 'start the worker',
            ),
          if (run.status != 'running' && training != null)
            MenuAction(
              'Repeat with changes…',
              Icons.tune_rounded,
              settings == null || !training.backend.ready
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (context) => TrainingDialog(
                        project: _project,
                        training: training,
                        initialDatasetId: run.datasetId,
                        initial: settings,
                        presets: _presets,
                      ),
                    ),
              note: 'start the worker',
            ),
          menuDivider,
          if (Directory(run.runDir).existsSync()) reveal(run.runDir),
          copy('Copy name', run.name),
          menuDivider,
          MenuAction(
            'Delete run…',
            Icons.delete_outline_rounded,
            run.status == 'running' || training == null
                ? null
                : () async {
                    final yes = await _confirm(
                      title: 'Delete ${run.name}?',
                      message:
                          'Its curves and checkpoints are deleted, so it can '
                          'no longer be resumed. The model it added to the '
                          'project stays.',
                      action: 'Delete run',
                    );
                    if (!yes) return;
                    _closeTab('$trainingTabPrefix${run.id}');
                    await training.remove(_project, run);
                  },
            danger: true,
          ),
        ];
      case EvaluationTarget(:final run):
        final evaluations = _evaluations;
        return [
          MenuAction(
            'Open',
            Icons.bar_chart_rounded,
            run.status == 'completed'
                ? () => _showTab('$runTabPrefix${run.id}')
                : null,
          ),
          if (run.status == 'running' && evaluations != null)
            MenuAction(
              'Stop',
              Icons.stop_rounded,
              () => evaluations.cancel(run.id),
            ),
          if (run.status == 'completed' && evaluations != null)
            MenuAction(
              evaluations.compared.contains(run.id)
                  ? 'Remove from comparison'
                  : 'Add to comparison',
              Icons.compare_arrows_rounded,
              () {
                evaluations.toggleCompare(run.id);
                if (evaluations.compared.length > 1) {
                  _showTab(
                    '$compareTabPrefix${evaluations.compared.join(',')}',
                  );
                }
              },
            ),
          menuDivider,
          if (File(run.resultPath).existsSync()) reveal(run.resultPath),
          menuDivider,
          MenuAction(
            'Delete run…',
            Icons.delete_outline_rounded,
            run.status == 'running' || evaluations == null
                ? null
                : () async {
                    final yes = await _confirm(
                      title: 'Delete this run?',
                      message:
                          'Its scores and result file are deleted. The model '
                          'and dataset are not touched.',
                      action: 'Delete run',
                    );
                    if (!yes) return;
                    _closeTab('$runTabPrefix${run.id}');
                    await evaluations.remove(run);
                  },
            danger: true,
          ),
        ];
      case NotebookTarget(:final path):
        return [
          MenuAction(
            'Open',
            Icons.menu_book_outlined,
            () => _showTab('$notebookTabPrefix$path'),
          ),
          MenuAction(
            'Rename…',
            Icons.drive_file_rename_outline_rounded,
            () => _renameNotebook(path),
            shortcut: 'F2',
          ),
          MenuAction('Duplicate', Icons.copy_all_rounded, () {
            final copy = _notebooks?.duplicate(path);
            setState(() {});
            if (copy != null) _showTab('$notebookTabPrefix$copy');
          }),
          menuDivider,
          reveal(path),
          copy('Copy path', path),
          copy('Copy relative path', p.relative(path, from: root)),
          menuDivider,
          MenuAction('Delete…', Icons.delete_outline_rounded, () async {
            final yes = await _confirm(
              title: 'Delete ${p.basename(path)}?',
              message:
                  'The notebook file is deleted from the project folder. '
                  'This cannot be undone.',
              action: 'Delete',
            );
            if (!yes) return;
            _closeTab('$notebookTabPrefix$path');
            try {
              File(path).deleteSync();
            } on FileSystemException {
              // Already gone.
            }
            setState(() {});
          }, danger: true),
        ];
    }
  }

  Future<void> _renameProject() async {
    await showRenameDialog(
      context,
      title: 'Rename project',
      current: _project.name,
      note:
          'Only the name changes. The project’s folder on disk keeps its '
          'name.',
      onSubmit: (name) => _projects.rename(_project.id, name),
    );
  }

  Future<void> _renameModel(Artifact artifact) async {
    await showRenameDialog(
      context,
      title: 'Rename model',
      current: artifact.displayName,
      note:
          'Only the name shown in ML Studio changes. The file '
          '${p.basename(Uri.parse(artifact.uri).toFilePath())} keeps its name.',
      onSubmit: (name) => _models.rename(_project.id, artifact.id, name),
    );
  }

  /// Asks for a new name for a notebook and renames it, with its tab.
  Future<void> _renameNotebook(String path) async {
    final notebooks = _notebooks;
    if (notebooks == null) return;
    final controller = notebooks.controller(path);
    final running = controller?.kernel.running ?? false;
    await showRenameDialog(
      context,
      title: 'Rename notebook',
      current: p.basenameWithoutExtension(path),
      suffix: '.ipynb',
      note: running
          ? 'Its kernel is stopped by renaming, so the variables in it are '
                'forgotten.'
          : null,
      onSubmit: (name) async {
        try {
          final target = await notebooks.rename(_project, path, name);
          if (!mounted) return null;
          setState(() {
            final old = '$notebookTabPrefix$path';
            final renamed = '$notebookTabPrefix$target';
            final at = _openTabs.indexOf(old);
            if (at >= 0) _openTabs[at] = renamed;
            if (_activeTab == old) _activeTab = renamed;
          });
          return null;
        } on FormatException catch (error) {
          return error.message;
        }
      },
    );
  }

  /// Opens the project's package manager.
  void _openPackages() {
    if (_packages == null) return;
    _showTab('$packagesTabPrefix${_project.id}');
  }

  /// Makes an empty notebook in the project and opens it.
  void _newNotebook() {
    final notebooks = _notebooks;
    if (notebooks == null) return;
    final path = notebooks.create(_project);
    setState(() {});
    _showTab('$notebookTabPrefix$path');
  }

  /// The preset a tab shows, if it shows one: its kind and name.
  (String, String)? _presetOf(String? tab) {
    if (tab == null || !tab.startsWith(presetTabPrefix)) return null;
    final rest = tab.substring(presetTabPrefix.length);
    final slash = rest.indexOf('/');
    return slash < 0
        ? null
        : (rest.substring(0, slash), rest.substring(slash + 1));
  }

  /// Asks which kind of run and what to call it, then makes the preset (with the settings a new run starts with) and opens it.
  Future<void> _newPreset() async {
    final presets = _presets;
    if (presets == null) return;
    final made = await showDialog<Preset?>(
      context: context,
      builder: (context) =>
          _NewPresetDialog(presets: presets, projectId: _project.id),
    );
    if (made != null && mounted) _showTab(made.tab);
  }

  /// The workflow a tab shows, if it shows one.
  String? _workflowName(String? tab) =>
      tab != null && tab.startsWith(workflowTabPrefix)
      ? tab.substring(workflowTabPrefix.length)
      : null;

  /// Asks for a name, makes the workflow (one empty training step to fill in) and opens it.
  Future<void> _newWorkflow() async {
    final workflows = _workflows;
    if (workflows == null) return;
    var made = '';
    final done = await showRenameDialog(
      context,
      title: 'New workflow',
      action: 'Make workflow',
      current: '',
      note: 'A workflow chains trainings and evaluations, and is kept in the project’s workflows folder.',
      onSubmit: (name) async {
        final problem = await workflows.create(_project.id, name.trim());
        if (problem == null) made = name.trim();
        return problem;
      },
    );
    if (done && mounted) _showTab('$workflowTabPrefix$made');
  }

  /// The notebook a tab shows, if it shows one.
  String? _notebookPath(String? tab) =>
      tab != null && tab.startsWith(notebookTabPrefix)
      ? tab.substring(notebookTabPrefix.length)
      : null;

  /// Opens the training dialog, with a dataset chosen if one is given.
  Future<void> _newTraining({String? datasetId}) async {
    final training = _training;
    if (training == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => TrainingDialog(
        project: _project,
        training: training,
        initialDatasetId: datasetId,
        presets: _presets,
      ),
    );
  }

  /// Makes a runnable ONNX model from a weights file of this project, then adds it to the project and opens it.
  Future<void> _makeRunnable(String artifactId) async {
    final entry = _models.entry(artifactId);
    if (entry == null) return;
    final source = Uri.parse(entry.$1.uri).toFilePath();
    final made = await showDialog<String>(
      context: context,
      builder: (context) => WeightsDialog(
        models: _models,
        projectRoot: _project.rootPath,
        source: source,
      ),
    );
    if (made == null || !mounted) return;
    // It is in the project's artifacts/models folder: listed by reference, never copied.
    await _models.import(_project, made);
    _openModelNamed(p.basename(made));
  }

  /// Opens a model of this project by its file name, if it is there.
  void _openModelNamed(String fileName) {
    for (final (artifact, _)
        in _models.modelsOf(_project.id) ?? const <ModelEntry>[]) {
      // By the file's name: the name a model is shown under can be changed.
      if (p.basename(Uri.parse(artifact.uri).toFilePath()) == fileName) {
        _models.open(artifact);
        _showTab('$modelTabPrefix${artifact.id}');
        return;
      }
    }
  }

  /// Opens the evaluation dialog, with a model chosen if one is given.
  Future<void> _newEvaluation({String? modelId, String? datasetId}) async {
    final evaluations = _evaluations;
    if (evaluations == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => EvaluationDialog(
        project: _project,
        evaluations: evaluations,
        initialModelId: modelId,
        initialDatasetId: datasetId,
        presets: _presets,
      ),
    );
  }

  Future<void> _importModel() => runImportFlow(
    context,
    project: _project,
    models: _models,
    pickModelFile: widget.pickModelFile,
  );

  Future<void> _performDeleteProject() async {
    final models = _models.modelsOf(_project.id) ?? const [];
    if (await _projects.delete(_project.id)) {
      for (final (artifact, _) in models) {
        _models.closeViewer(artifact.id);
      }
      _models.forget(_project.id);
      _datasets?.forget(_project.id);
      _evaluations?.forget(_project.id);
      _training?.forget(_project.id);
      _workflows?.forget(_project.id);
      _presets?.forget(_project.id);
      _notebooks?.forgetProject(_project);
      _packages?.forget(_project);
      await widget.tasks.refresh();
      _projects.closeActive();
    }
  }

  @override
  Widget build(BuildContext context) {
    _rememberLayout();
    _syncPlaygroundCommand();
    final p = context.pal;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _projects,
        widget.tasks,
        _models,
        widget.log,
        widget.themeController,
      ]),
      builder: (context, _) => Scaffold(
        backgroundColor: p.bg,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _titleBar(context),
            if (_projects.error case final error?)
              DrawBottomBorder(
                color: p.err.withValues(alpha: 0.35),
                child: Container(
                  color: p.err.withValues(alpha: 0.12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, size: 15, color: p.err),
                      const SizedBox(width: 8),
                      Expanded(
                        child: T(
                          '${error.message} (ref ${error.diagnosticId})',
                          size: 12.5,
                          color: p.text,
                        ),
                      ),
                      Btn(
                        label: 'Dismiss',
                        height: 26,
                        outlined: true,
                        onClick: _projects.clearError,
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(child: LayoutBuilder(builder: _panels)),
            _statusBar(context),
          ],
        ),
      ),
    );
  }

  Widget _panels(BuildContext context, BoxConstraints size) {
    // Panels shrink with the window so the centre never disappears.
    // One rail on each side, the same width.
    final maxSide = ((size.maxWidth - NavigatorStrip.width * 2) * 0.3).clamp(
      0.0,
      double.infinity,
    );
    final left = _left.clamp(0.0, maxSide);
    final right = _right.clamp(0.0, maxSide);
    final bottom = _bottom.clamp(0.0, size.maxHeight * 0.6);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showLeft) ...[
          SizedBox(
            width: left + NavigatorStrip.width,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _navigatorStrip(),
                Expanded(child: _navigator(context)),
              ],
            ),
          ),
          _Handle(
            axis: Axis.horizontal,
            onDrag: (d) => setState(() => _left = (left + d).clamp(180, 380)),
          ),
        ],
        Expanded(
          child: Column(
            children: [
              Expanded(child: _centre(context)),
              if (_showBottom) ...[
                _Handle(
                  axis: Axis.vertical,
                  onDrag: (d) =>
                      setState(() => _bottom = (bottom - d).clamp(120, 600)),
                ),
                SizedBox(
                  height: bottom,
                  child: TaskPanel(
                    controller: widget.tasks,
                    log: widget.log,
                    activeProjectId: _project.id,
                    onClose: () => setState(() => _showBottom = false),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_showRight) ...[
          _Handle(
            axis: Axis.horizontal,
            onDrag: (d) => setState(() => _right = (right - d).clamp(200, 420)),
          ),
          SizedBox(
            width: right,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InspectorStrip(
                  current: _inspectorTab,
                  onSelect: (tab) {
                    setState(() => _inspectorTab = tab);
                    _remember();
                  },
                ),
                Expanded(child: _inspectorBody(context)),
              ],
            ),
          ),
        ],
        _rightToolbar(context),
      ],
    );
  }

  InspectorTab _inspectorTab = InspectorTab.details;

  /// What the open editor is, for Help.
  HelpKind _helpKind(String? tab) {
    if (tab == null || tab == _overviewTab) return HelpKind.overview;
    if (tab == projectEditorTab) return HelpKind.projectEditor;
    if (tab == settingsTab) return HelpKind.settings;
    if (tab.startsWith(packagesTabPrefix)) return HelpKind.environment;
    if (tab.startsWith(mediaTabPrefix)) return HelpKind.mediaViewer;
    if (_toolOf(tab) case final tool?) {
      return switch (tool) {
        ModelTool.playground => HelpKind.playground,
        ModelTool.benchmark => HelpKind.benchmark,
        ModelTool.compare => HelpKind.modelComparison,
      };
    }
    if (_artifactId(tab) case final id?) {
      return _models.entry(id)?.$1.artifactKind == 'weights_only'
          ? HelpKind.weights
          : HelpKind.model;
    }
    if (_datasetId(tab) != null) return HelpKind.dataset;
    if (_notebookPath(tab) != null) return HelpKind.notebook;
    if (_workflowName(tab) != null) return HelpKind.workflow;
    if (_presetOf(tab) != null) return HelpKind.preset;
    if (tab.startsWith(trainingTabPrefix)) return HelpKind.training;
    if (tab.startsWith(compareTabPrefix)) return HelpKind.comparison;
    if (tab.startsWith(runTabPrefix)) return HelpKind.evaluation;
    return HelpKind.overview;
  }

  Widget _inspectorBody(BuildContext context) => switch (_inspectorTab) {
    InspectorTab.details => _inspector(context),
    InspectorTab.help => HelpInspector(topic: helpFor(_helpKind(_activeTab))),
  };

  NavigatorTab _navigatorTab = NavigatorTab.project;

  /// The rail of icons beside the left pane: the project's tree, a search, its issues, its runs.
  Widget _navigatorStrip() {
    final warnings = _warningsSnapshot();
    return NavigatorStrip(
      current: _navigatorTab,
      onSelect: (tab) {
        setState(() => _navigatorTab = tab);
        _remember();
      },
      issues: warnings.totalCount,
      issuesAreErrors: warnings.errorCount > 0,
      busy:
          (_workflows?.runningOf(_project.id).isNotEmpty ?? false) ||
          (_training?.live.isNotEmpty ?? false) ||
          (_evaluations?.progress.isNotEmpty ?? false),
    );
  }

  /// What the strip chose to show.
  Widget _navigator(BuildContext context) => switch (_navigatorTab) {
    NavigatorTab.project => ProjectPane(
      project: _project,
      models: _models,
      activeTab: _activeTab ?? '',
      overviewTabId: _overviewTab,
      onOpenOverview: () => _showTab(_overviewTab),
      onOpenModel: (artifact) {
        _models.open(artifact, saved: _keeper.state.models[artifact.id]);
        _showTab('$modelTabPrefix${artifact.id}');
      },
      initialCollapsed: _keeper.state.collapsed,
      onCollapsedChanged: (collapsed) =>
          _keeper.update((s) => s.copyWith(collapsed: collapsed)),
      onOpenNotebook: _notebooks == null
          ? null
          : (path) => _showTab('$notebookTabPrefix$path'),
      onNewNotebook: _notebooks == null ? null : _newNotebook,
      menuFor: _explorerMenu,
      onOpenEnvironment: _packages == null ? null : _openPackages,
      onOpenProject: () => _showTab(projectEditorTab),
      workflows: _workflows,
      onOpenWorkflow: _workflows == null
          ? null
          : (name) => _showTab('$workflowTabPrefix$name'),
      onNewWorkflow: _workflows == null ? null : _newWorkflow,
      presets: _presets,
      onOpenPreset: _presets == null ? null : (preset) => _showTab(preset.tab),
      onNewPreset: _presets == null ? null : _newPreset,
      onImportModel:
          _models.canImport && !_models.importing.contains(_project.id)
          ? _importModel
          : null,
      datasets: _datasets,
      evaluations: _evaluations,
      onOpenDataset: (dataset) {
        _openDataset(dataset);
        _showTab('$datasetTabPrefix${dataset.id}');
      },
      onOpenRun: (run) => _showTab('$runTabPrefix${run.id}'),
      onAddDataset: _datasets == null ? null : _addDataset,
      onNewEvaluation: _evaluations == null ? null : _newEvaluation,
      training: _training,
      onOpenTraining: (run) => _showTab('$trainingTabPrefix${run.id}'),
      onNewTraining: _training == null ? null : _newTraining,
    ),
    NavigatorTab.issues => Builder(
      builder: (context) {
        final activeId = _artifactId(_activeTab);
        return WarningsPane(
          snapshot: _warningsSnapshot(),
          activeModelName: activeId == null
              ? null
              : _models.entry(activeId)?.$1.displayName,
          onOpenModel: (artifact) {
            _models.open(artifact);
            _showTab('$modelTabPrefix${artifact.id}');
          },
          onOpenSettings: () => _showTab(settingsTab),
        );
      },
    ),
    NavigatorTab.runs => ListenableBuilder(
      listenable: Listenable.merge([?_training, ?_evaluations, ?_workflows]),
      builder: (context, _) => RunsNavigator(
        project: _project,
        training: _training,
        evaluations: _evaluations,
        workflows: _workflows,
        onOpenTraining: (run) => _showTab('$trainingTabPrefix${run.id}'),
        onOpenEvaluation: (run) => _showTab('$runTabPrefix${run.id}'),
        onOpenWorkflow: (name) => _showTab('$workflowTabPrefix$name'),
      ),
    ),
  };

  Widget _titleBar(BuildContext context) {
    final p = context.pal;

    return DrawBottomBorder(
      color: p.border,
      child: Container(
        height: 28,
        color: p.panel,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => widget.windowController.startDrag(),
                onDoubleTap: () => widget.windowController.toggleZoom(),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(
                left: _isMacDesktop ? 76 : 12,
                right: _isMacDesktop ? 76 : 12,
              ),
              child: Center(
                // What the app is doing, or where you are when it is doing nothing.
                child: Builder(
                  builder: (context) {
                    final sources = ActivitySources(
                      project: _project,
                      models: _models,
                      tasks: widget.tasks,
                      env: AppServices.of(context).envActivity,
                      training: _training,
                      evaluations: _evaluations,
                      workflows: _workflows,
                    );
                    return ListenableBuilder(
                      listenable: sources.changes,
                      builder: (context, _) => ActivityViewer(
                        activities: sources.current(),
                        idle: [_project.name],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rightToolbar(BuildContext context) {
    final p = context.pal;
    final runningTasks = widget.tasks.tasks.any((t) => !t.status.isTerminal);

    return DrawLeftBorder(
      color: p.border,
      child: Container(
        width: NavigatorStrip.width,
        color: p.panel,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            _toggle(
              'Toggle inspector pane',
              Icons.vertical_split_outlined,
              _showRight,
              _toggleInspector,
              size: 32,
              iconSize: 18,
            ),
            const SizedBox(height: 4),
            _railBadgeButton(
              tooltip: 'Toggle task panel',
              icon: Icons.terminal_rounded,
              active: _showBottom,
              dotColor: runningTasks ? p.accent : null,
              onClick: () => setState(() => _showBottom = !_showBottom),
            ),
          ],
        ),
      ),
    );
  }

  Widget _railBadgeButton({
    required String tooltip,
    required IconData icon,
    required bool active,
    required Color? dotColor,
    required VoidCallback onClick,
  }) {
    final p = context.pal;
    return IconBtn(
      tooltip: tooltip,
      size: 32,
      iconSize: 18,
      active: active,
      onClick: onClick,
      child: SizedBox(
        width: 28,
        height: 28,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, size: 18, color: active ? p.accent : p.muted),
            if (dotColor != null)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: p.panel, width: 1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _toggle(
    String tooltip,
    IconData icon,
    bool selected,
    VoidCallback toggle, {
    double size = 26,
    double iconSize = 14,
  }) => IconBtn(
    tooltip: tooltip,
    icon: icon,
    size: size,
    iconSize: iconSize,
    active: selected,
    onClick: () => setState(toggle),
  );

  /// The path to the open editor, as the jump bar shows it.
  List<JumpSegment> _jumpSegments(String tab) {
    final project = JumpSegment(
      label: _project.name,
      icon: Icons.folder_rounded,
      siblings: [
        JumpItem(
          label: 'Overview',
          icon: Icons.dashboard_outlined,
          selected: tab == _overviewTab,
          open: () => _showTab(_overviewTab),
        ),
        JumpItem(
          label: 'Project settings',
          icon: Icons.tune_rounded,
          selected: tab == projectEditorTab,
          open: () => _showTab(projectEditorTab),
        ),
        if (_packages != null)
          JumpItem(
            label: 'Environment',
            icon: Icons.inventory_2_outlined,
            selected: tab.startsWith(packagesTabPrefix),
            open: _openPackages,
          ),
      ],
    );
    JumpSegment folder(String label, List<JumpItem> items) =>
        JumpSegment(label: label, icon: Icons.folder_rounded, siblings: items);
    List<JumpItem> models(bool weights, String? current) => [
      for (final (a, _)
          in _models.modelsOf(_project.id) ?? const <ModelEntry>[])
        if ((a.artifactKind == 'weights_only') == weights)
          JumpItem(
            label: a.displayName,
            icon: weights
                ? Icons.data_array_rounded
                : Icons.account_tree_rounded,
            selected: a.id == current,
            open: () {
              _models.open(a);
              _showTab('$modelTabPrefix${a.id}');
            },
          ),
    ];

    if (tab == _overviewTab) {
      return [
        project,
        const JumpSegment(label: 'Overview', icon: Icons.dashboard_outlined),
      ];
    }
    if (tab == projectEditorTab) {
      return [
        project,
        const JumpSegment(label: 'Settings', icon: Icons.tune_rounded),
      ];
    }
    if (tab == settingsTab) {
      return [
        const JumpSegment(label: 'Settings', icon: Icons.settings_rounded),
      ];
    }
    if (tab.startsWith(packagesTabPrefix)) {
      return [
        project,
        const JumpSegment(
          label: 'Environment',
          icon: Icons.inventory_2_outlined,
        ),
      ];
    }
    final modelId = _artifactId(tab) ?? _playgroundId(tab);
    if (modelId != null) {
      final entry = _models.entry(modelId);
      final weights = entry?.$1.artifactKind == 'weights_only';
      return [
        project,
        folder(
          weights ? 'artifacts/weights' : 'artifacts/models',
          models(weights, modelId),
        ),
        JumpSegment(
          label: entry?.$1.displayName ?? '',
          icon: weights ? Icons.data_array_rounded : Icons.account_tree_rounded,
        ),
        if (_toolOf(tab) case final tool?)
          JumpSegment(label: tool.label, icon: tool.icon),
      ];
    }
    if (_datasetId(tab) case final id?) {
      return [
        project,
        folder('datasets', [
          for (final d
              in _datasets?.datasetsOf(_project.id) ?? const <Dataset>[])
            JumpItem(
              label: d.name,
              icon: Icons.table_chart_outlined,
              selected: d.id == id,
              open: () {
                _openDataset(d);
                _showTab('$datasetTabPrefix${d.id}');
              },
            ),
        ]),
        JumpSegment(
          label: _datasets?.entry(id)?.name ?? '',
          icon: Icons.table_chart_outlined,
        ),
      ];
    }
    if (_notebookPath(tab) case final path?) {
      final dir = Directory(p.join(_project.rootPath, 'notebooks'));
      final files = <String>[
        if (dir.existsSync())
          for (final f in dir.listSync(followLinks: false))
            if (f is File && f.path.toLowerCase().endsWith('.ipynb')) f.path,
      ]..sort();
      return [
        project,
        folder('notebooks', [
          for (final f in files)
            JumpItem(
              label: p.basenameWithoutExtension(f),
              icon: Icons.article_outlined,
              selected: f == path,
              open: () => _showTab('$notebookTabPrefix$f'),
            ),
        ]),
        JumpSegment(
          label: p.basenameWithoutExtension(path),
          icon: Icons.article_outlined,
        ),
      ];
    }
    if (_workflowName(tab) case final name?) {
      return [
        project,
        folder('workflows', [
          for (final w
              in _workflows?.workflowsOf(_project.id) ?? const <WorkflowDef>[])
            JumpItem(
              label: w.name,
              icon: Icons.account_tree_outlined,
              selected: w.name == name,
              open: () => _showTab('$workflowTabPrefix${w.name}'),
            ),
        ]),
        JumpSegment(label: name, icon: Icons.account_tree_outlined),
      ];
    }
    if (_trainingRun(tab) case final run?) {
      return [
        project,
        folder('runs/training', [
          for (final r
              in _training?.runsOf(_project.id) ?? const <TrainingRun>[])
            JumpItem(
              label: r.name,
              icon: Icons.model_training_rounded,
              selected: r.id == run.id,
              open: () => _showTab('$trainingTabPrefix${r.id}'),
            ),
        ]),
        JumpSegment(label: run.name, icon: Icons.model_training_rounded),
      ];
    }
    if (_run(tab) case final run?) {
      return [
        project,
        folder('runs/evaluations', [
          for (final r
              in _evaluations?.runsOf(_project.id) ?? const <EvaluationRun>[])
            if (r.status == 'completed')
              JumpItem(
                label: '${r.modelName} on ${r.datasetName}',
                icon: Icons.bar_chart_rounded,
                selected: r.id == run.id,
                open: () => _showTab('$runTabPrefix${r.id}'),
              ),
        ]),
        JumpSegment(
          label: '${run.modelName} on ${run.datasetName}',
          icon: Icons.bar_chart_rounded,
        ),
      ];
    }
    if (_presetOf(tab) case final preset?) {
      return [
        project,
        folder('workflows/presets/${preset.$1}', [
          for (final x in _presets?.presetsOf(_project.id) ?? const <Preset>[])
            if (x.kind == preset.$1)
              JumpItem(
                label: x.name,
                icon: Icons.tune_rounded,
                selected: x.name == preset.$2,
                open: () => _showTab(x.tab),
              ),
        ]),
        JumpSegment(label: preset.$2, icon: Icons.tune_rounded),
      ];
    }
    if (tab.startsWith(compareTabPrefix)) {
      return [
        project,
        const JumpSegment(label: 'Compare runs', icon: Icons.bar_chart_rounded),
      ];
    }
    return [project];
  }

  Widget _jumpBar(String tab) => JumpBar(
    segments: _jumpSegments(tab),
    canGoBack: _step(-1) != null,
    canGoForward: _step(1) != null,
    onBack: () => _walk(-1),
    onForward: () => _walk(1),
  );

  Widget _centre(BuildContext context) {
    final p = context.pal;
    final active = _activeTab;
    if (active == null) {
      return Container(
        color: p.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: RepaintBoundary(child: DotPatternBackground()),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: AppCard(
                  constraints: const BoxConstraints(maxWidth: 400),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.account_tree_outlined,
                        size: 28,
                        color: p.accent,
                      ),
                      const SizedBox(height: 12),
                      T(_project.name, size: 15, weight: FontWeight.w600),
                      const SizedBox(height: 6),
                      T(
                        'Select Overview or a model from the side pane.',
                        size: 12.5,
                        color: p.muted,
                        align: TextAlign.center,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 14),
                      Btn(
                        label: 'Open Overview',
                        outlined: true,
                        onClick: () => _showTab(_overviewTab),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final viewer = _models.viewer(_artifactId(active) ?? '');

    return Container(
      color: p.bg,
      child: Column(
        children: [
          // Where this editor is, above the tabs that hold it.
          _jumpBar(active),
          // The tab strip scrolls to the chosen tab when it is out of sight.
          Builder(
            builder: (context) {
              _revealActiveTab(active);
              return const SizedBox.shrink();
            },
          ),
          Container(
            height: 52,
            color: p.bg,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: p.container,
                borderRadius: BorderRadius.circular(kRadiusSurface),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _tabScroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        // The tabs fill the height of the tray.
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final tab in _openTabs)
                            KeyedSubtree(
                              key: _tabKeys.putIfAbsent(tab, GlobalKey.new),
                              child: _TabPill(
                                key: ValueKey('tab-$tab'),
                                label: _title(tab),
                                iconOnly: tab == _overviewTab,
                                status: _tabStatus(p, tab),
                                icon: tab == settingsTab
                                    ? Icons.settings_rounded
                                    : tab == projectEditorTab
                                    ? Icons.tune_rounded
                                    : tab == _overviewTab
                                    ? Icons.dashboard_outlined
                                    : tab.startsWith(mediaTabPrefix)
                                    ? Icons.photo_library_outlined
                                    : _toolOf(tab) != null
                                    ? _toolOf(tab)!.icon
                                    : tab.startsWith(datasetTabPrefix)
                                    ? Icons.dataset_outlined
                                    : tab.startsWith(packagesTabPrefix)
                                    ? Icons.inventory_2_outlined
                                    : tab.startsWith(workflowTabPrefix)
                                    ? Icons.account_tree_outlined
                                    : tab.startsWith(presetTabPrefix)
                                    ? Icons.tune_rounded
                                    : tab.startsWith(notebookTabPrefix)
                                    ? Icons.menu_book_outlined
                                    : tab.startsWith(trainingTabPrefix)
                                    ? Icons.model_training_rounded
                                    : tab.startsWith(runTabPrefix) ||
                                          tab.startsWith(compareTabPrefix)
                                    ? Icons.bar_chart_rounded
                                    : Icons.account_tree_rounded,
                                selected: tab == active,
                                onSelect: () => _showTab(tab),
                                onClose: () => _closeTab(tab),
                                onMenu: (at) => _tabMenu(context, tab, at),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Builder(
                    builder: (context) => IconBtn(
                      key: const ValueKey('tab-list'),
                      tooltip: 'Open editors',
                      icon: Icons.expand_more_rounded,
                      size: 28,
                      iconSize: 18,
                      onClick: () {
                        final box = context.findRenderObject()! as RenderBox;
                        showContextMenu(
                          context,
                          box.localToGlobal(Offset(0, box.size.height + 6)),
                          [
                            for (final tab in _openTabs)
                              MenuAction(
                                _title(tab),
                                tab == active
                                    ? Icons.check_rounded
                                    : Icons.tab_outlined,
                                () => _showTab(tab),
                              ),
                          ],
                          title: 'Open editors (${_openTabs.length})',
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _media[active] != null
                ? MediaViewer(
                    key: ValueKey(active),
                    controller: _media[active]!,
                    others: () => [
                      for (final MapEntry(:key, :value) in _media.entries)
                        if (key != active && value.picture != null)
                          (
                            title: value.source.title,
                            media: value.picture!.media,
                          ),
                    ],
                  )
                : _toolOf(active) == ModelTool.playground &&
                      _chats[_playgroundId(active)] != null
                ? ChatView(
                    key: ValueKey(active),
                    controller: _chats[_playgroundId(active)]!,
                    onOpenSettings: () => _showTab(settingsTab),
                  )
                : _toolOf(active) != null &&
                      _playgrounds[_playgroundId(active)] != null
                ? PlaygroundView(
                    key: ValueKey(active),
                    tool: _toolOf(active)!,
                    controller: _playgrounds[_playgroundId(active)]!,
                    onOpenMedia: _openMedia,
                    onOpenSettings: () => _showTab(settingsTab),
                  )
                : _datasets?.view(_datasetId(active) ?? '') != null
                ? DatasetView(
                    key: ValueKey(active),
                    controller: _datasets!.view(_datasetId(active)!)!,
                    onOpenMedia: _openMedia,
                  )
                : active.startsWith(packagesTabPrefix) && _packages != null
                ? PackagesView(
                    key: ValueKey(active),
                    packages: _packages!,
                    project: _project,
                    otherPython: _notebooks?.chosenPython(_project),
                    onRestartKernels: _notebooks == null
                        ? null
                        : () => _notebooks!.stopKernels(_project),
                  )
                : _workflowName(active) != null && _workflows != null
                ? WorkflowView(
                    key: ValueKey(active),
                    controller: _workflows!,
                    presets: _presets,
                    projectId: _project.id,
                    name: _workflowName(active)!,
                    datasetNames: [
                      for (final d
                          in _datasets?.datasetsOf(_project.id) ??
                              const <Dataset>[])
                        d.name,
                    ],
                    modelChoices: [
                      for (final (artifact, _)
                          in _models.modelsOf(_project.id) ??
                              const <ModelEntry>[])
                        if (artifact.artifactKind != 'weights_only')
                          (
                            artifact.displayName,
                            Uri.parse(artifact.uri).toFilePath(),
                          ),
                    ],
                    onRenamed: (name) {
                      _closeTab(active);
                      _showTab('$workflowTabPrefix$name');
                    },
                    onDeleted: () => _closeTab(active),
                  )
                : _presetOf(active) != null && _presets != null
                ? PresetView(
                    key: ValueKey(active),
                    controller: _presets!,
                    projectId: _project.id,
                    kind: _presetOf(active)!.$1,
                    name: _presetOf(active)!.$2,
                    datasetNames: [
                      for (final d
                          in _datasets?.datasetsOf(_project.id) ??
                              const <Dataset>[])
                        d.name,
                    ],
                    modelChoices: [
                      for (final (artifact, _)
                          in _models.modelsOf(_project.id) ??
                              const <ModelEntry>[])
                        if (artifact.artifactKind != 'weights_only')
                          (
                            artifact.displayName,
                            Uri.parse(artifact.uri).toFilePath(),
                          ),
                    ],
                    onRenamed: (preset) {
                      _closeTab(active);
                      _showTab(preset.tab);
                    },
                    onDeleted: () => _closeTab(active),
                  )
                : _notebookPath(active) != null && _notebooks != null
                ? NotebookView(
                    key: ValueKey(active),
                    controller: _notebooks!.open(
                      _project,
                      _notebookPath(active)!,
                    ),
                    onManagePackages: _packages == null ? null : _openPackages,
                  )
                : _trainingRun(active) != null
                ? TrainingView(
                    key: ValueKey(active),
                    training: _training!,
                    runId: _trainingRun(active)!.id,
                    project: _project,
                    onOpenModel: _openModelNamed,
                  )
                : _run(active) != null
                ? EvaluationView(
                    key: ValueKey(active),
                    evaluations: _evaluations!,
                    run: _run(active)!,
                  )
                : _compared(active).length > 1
                ? CompareView(
                    key: ValueKey(active),
                    evaluations: _evaluations!,
                    runs: _compared(active),
                  )
                : viewer != null
                ? ModelTab(
                    key: ValueKey(active),
                    models: _models,
                    artifactId: _artifactId(active)!,
                    onOpenPlayground: () =>
                        _openPlayground(_artifactId(active)!),
                    onOpenBenchmark:
                        _models.entry(_artifactId(active)!)?.$1.format == 'gguf'
                        ? null
                        : () => _openTool(
                            ModelTool.benchmark,
                            _artifactId(active)!,
                          ),
                    onOpenCompare:
                        _models.entry(_artifactId(active)!)?.$1.format == 'gguf'
                        ? null
                        : () => _openTool(
                            ModelTool.compare,
                            _artifactId(active)!,
                          ),
                    onEvaluate:
                        _evaluations == null ||
                            _datasets?.datasetsOf(_project.id)?.isEmpty != false
                        ? null
                        : () => _newEvaluation(modelId: _artifactId(active)),
                    onMakeRunnable: () => _makeRunnable(_artifactId(active)!),
                  )
                : active == projectEditorTab
                ? ProjectEditor(
                    key: ValueKey('$projectEditorTab-${_project.id}'),
                    initial: _section,
                    onSectionChanged: (section) {
                      _section = section;
                      _remember();
                    },
                    project: _project,
                    models: _models,
                    datasets: _datasets,
                    packages: _packages,
                    hostCall: widget.hostCall,
                    canDelete:
                        !widget.tasks.hasUnfinished(_project.id) &&
                        !_models.importing.contains(_project.id),
                    onDelete: _performDeleteProject,
                    onRename: _renameProject,
                    onOpenEnvironment: _packages == null ? null : _openPackages,
                    onImportModel:
                        _models.canImport &&
                            !_models.importing.contains(_project.id)
                        ? _importModel
                        : null,
                    onAddDataset: _datasets == null ? null : _addDataset,
                    onConfigSaved: () => setState(() {}),
                    sandbox: _notebooks == null
                        ? null
                        : SandboxSettings(
                            project: _project,
                            notebooks: _notebooks!,
                          ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      const Positioned.fill(
                        child: RepaintBoundary(child: DotPatternBackground()),
                      ),
                      if (active == settingsTab)
                        RuntimeView(
                          worker: widget.tasks.worker,
                          themeController: widget.themeController,
                        )
                      else
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            _models,
                            ?_datasets,
                            ?_evaluations,
                            ?_training,
                          ]),
                          builder: (context, _) => ProjectView(
                            key: ValueKey(_project.id),
                            project: _project,
                            summary: ProjectSummary(
                              models:
                                  _models.modelsOf(_project.id)?.length ?? 0,
                              datasets:
                                  _datasets?.datasetsOf(_project.id)?.length ??
                                  0,
                              runs:
                                  _evaluations?.runsOf(_project.id)?.length ??
                                  0,
                              training:
                                  _training?.runsOf(_project.id)?.length ?? 0,
                            ),
                            onRename: _renameProject,
                            onOpenPackages: _packages == null
                                ? null
                                : _openPackages,
                            onOpenSettings: () => _showTab(projectEditorTab),
                            onNewNotebook: _notebooks == null
                                ? null
                                : _newNotebook,
                            onNewTraining:
                                _training == null ||
                                    (_datasets
                                            ?.datasetsOf(_project.id)
                                            ?.isEmpty ??
                                        true)
                                ? null
                                : () => _newTraining(),
                            onImportModel:
                                _models.canImport &&
                                    !_models.importing.contains(_project.id)
                                ? _importModel
                                : null,
                            onAddDataset: _datasets == null
                                ? null
                                : _addDataset,
                            onNewEvaluation:
                                _evaluations == null ||
                                    (_models.modelsOf(_project.id)?.isEmpty ??
                                        true) ||
                                    (_datasets
                                            ?.datasetsOf(_project.id)
                                            ?.isEmpty ??
                                        true)
                                ? null
                                : () => _newEvaluation(),
                            onTryModel: () {
                              final first = _models
                                  .modelsOf(_project.id)
                                  ?.map((e) => e.$1)
                                  .where(
                                    (a) => _models.playgroundBlocked(a) == null,
                                  )
                                  .firstOrNull;
                              if (first != null) _openPlayground(first.id);
                            },
                            models: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ModelList(
                                  project: _project,
                                  models: _models,
                                  pickModelFile: widget.pickModelFile,
                                  onOpen: (artifact) {
                                    _models.open(artifact);
                                    _showTab('$modelTabPrefix${artifact.id}');
                                  },
                                  onRemoved: (id) =>
                                      _closeTab('$modelTabPrefix$id'),
                                  onPlayground: (artifact) =>
                                      _openPlayground(artifact.id),
                                  onEvaluate:
                                      _evaluations == null ||
                                          (_datasets
                                                  ?.datasetsOf(_project.id)
                                                  ?.isEmpty ??
                                              true)
                                      ? null
                                      : (artifact) => _newEvaluation(
                                          modelId: artifact.id,
                                        ),
                                ),
                                if (_datasets case final datasets?) ...[
                                  const SizedBox(height: 14),
                                  DatasetList(
                                    project: _project,
                                    datasets: datasets,
                                    onOpen: (dataset) {
                                      _openDataset(dataset);
                                      _showTab(
                                        '$datasetTabPrefix${dataset.id}',
                                      );
                                    },
                                    onRemoved: (id) =>
                                        _closeTab('$datasetTabPrefix$id'),
                                  ),
                                ],
                                if (_training case final training?) ...[
                                  const SizedBox(height: 14),
                                  TrainingList(
                                    project: _project,
                                    training: training,
                                    onOpen: (run) =>
                                        _showTab('$trainingTabPrefix${run.id}'),
                                    onRemoved: (id) =>
                                        _closeTab('$trainingTabPrefix$id'),
                                  ),
                                ],
                                if (_evaluations case final evaluations?) ...[
                                  const SizedBox(height: 14),
                                  EvaluationList(
                                    project: _project,
                                    evaluations: evaluations,
                                    onOpen: (run) =>
                                        _showTab('$runTabPrefix${run.id}'),
                                    onCompare: (ids) => _showTab(
                                      '$compareTabPrefix${ids.join(',')}',
                                    ),
                                    onRemoved: (id) =>
                                        _closeTab('$runTabPrefix$id'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// The facts about a dataset, beside its tab.
  Widget _datasetInspector(BuildContext context, Dataset dataset) {
    final p = context.pal;
    final found = _datasets?.view(dataset.id)?.description;
    return InspectorPanel(
      targetBadge: 'Dataset',
      targetColor: p.accent,
      onClose: () => setState(() => _showRight = false),
      sections: [
        InspectorSectionData(
          id: 'dataset',
          title: 'DATASET',
          entries: [
            InspectorEntry(label: 'Name', value: dataset.name, mono: false),
            InspectorEntry(label: 'Format', value: dataset.format),
            InspectorEntry(label: 'Task', value: dataset.task),
            InspectorEntry(label: 'Location', value: dataset.path),
            InspectorEntry(label: 'Samples', value: '${dataset.sampleCount}'),
            InspectorEntry(label: 'Classes', value: '${dataset.classCount}'),
            InspectorEntry(
              label: 'Split',
              value: dataset.splitJson == null
                  ? "the dataset's own"
                  : "this project's",
              mono: false,
            ),
            InspectorEntry(label: 'Fingerprint', value: dataset.fingerprint),
          ],
        ),
        if (found != null)
          InspectorSectionData(
            id: 'contents',
            title: 'CONTENTS',
            entries: [
              for (final e in found.splits.entries)
                InspectorEntry(label: e.key, value: '${e.value}'),
              if (found.boxCount > 0)
                InspectorEntry(label: 'Boxes', value: '${found.boxCount}'),
              InspectorEntry(
                label: 'Problems',
                value: '${found.problemCount}',
                valueColor: found.problemCount > 0 ? p.warn : p.ok,
              ),
            ],
          ),
      ],
    );
  }

  /// The facts about an evaluation run, beside its tab.
  Widget _runInspector(BuildContext context, EvaluationRun run) {
    final p = context.pal;
    return InspectorPanel(
      targetBadge: 'Run',
      targetColor: p.accent,
      onClose: () => setState(() => _showRight = false),
      sections: [
        InspectorSectionData(
          id: 'run',
          title: 'EVALUATION',
          entries: [
            InspectorEntry(label: 'Model', value: run.modelName, mono: false),
            InspectorEntry(
              label: 'Dataset',
              value: run.datasetName,
              mono: false,
            ),
            InspectorEntry(label: 'Task', value: run.task),
            InspectorEntry(
              label: 'Split',
              value: run.split.isEmpty ? 'all samples' : run.split,
              mono: false,
            ),
            InspectorEntry(label: 'Status', value: run.status),
            InspectorEntry(
              label: 'Started',
              value: '${run.createdAt.toLocal()}'.split('.').first,
            ),
            InspectorEntry(label: 'Result file', value: run.resultPath),
          ],
        ),
      ],
    );
  }

  /// What the open workflow, preset, environment, training run or notebook is, or null when the tab is none of those.
  ItemDetails? _itemDetails(BuildContext context) {
    final pal = context.pal;
    final tab = _activeTab;
    if (tab == null) return null;
    if (_workflowName(tab) case final name?) {
      final workflow = _workflows?.workflow(_project.id, name);
      if (workflow == null) return null;
      return workflowDetails(
        pal,
        workflow,
        _workflows!.runsOf(_project.id, name),
        projectRoot: _project.rootPath,
      );
    }
    if (_presetOf(tab) case final preset?) {
      final found = _presets?.preset(_project.id, preset.$1, preset.$2);
      if (found == null) return null;
      return presetDetails(found, projectRoot: _project.rootPath);
    }
    if (tab.startsWith(packagesTabPrefix) && _packages != null) {
      return environmentDetails(pal, _packages!.of(_project));
    }
    if (_trainingRun(tab) case final run?) return trainingDetails(pal, run);
    if (_notebookPath(tab) case final path?) return notebookDetails(path);
    return null;
  }

  Widget _inspector(BuildContext context) {
    final p = context.pal;
    final viewer = _models.viewer(_artifactId(_activeTab) ?? '');
    if (viewer != null && viewer.isWeightsOnly) {
      return _weightsInspector(context, _artifactId(_activeTab)!);
    }
    if (viewer != null) {
      return NodeInspector(
        controller: viewer,
        onClose: () => setState(() => _showRight = false),
      );
    }
    if (_datasetId(_activeTab) case final id?) {
      final dataset = _datasets?.entry(id);
      if (dataset != null) return _datasetInspector(context, dataset);
    }
    if (_run(_activeTab ?? '') case final run?) {
      return _runInspector(context, run);
    }
    // The other editors say what they have open too, in place of the project's own facts.
    final details = _itemDetails(context);
    if (details != null) {
      return InspectorPanel(
        targetBadge: details.badge,
        targetColor: p.accent,
        onClose: () => setState(() => _showRight = false),
        sections: details.sections,
      );
    }
    final cfg = ProjectFolder.readSync(_project.rootPath);

    return InspectorPanel(
      targetBadge: 'Project',
      targetColor: p.accent,
      onClose: () => setState(() => _showRight = false),
      sections: [
        InspectorSectionData(
          id: 'identity',
          title: 'IDENTITY',
          entries: [
            InspectorEntry(label: 'Name', value: _project.name, mono: false),
            InspectorEntry(label: 'ID', value: _project.id),
            InspectorEntry(label: 'Folder', value: _project.rootPath),
            if (cfg.description.isNotEmpty)
              InspectorEntry(
                label: 'Notes',
                value: cfg.description,
                mono: false,
              ),
          ],
        ),
        InspectorSectionData(
          id: 'configuration',
          title: 'CONFIGURATION',
          entries: [
            InspectorEntry(label: 'Format', value: cfg.defaultFormat),
            InspectorEntry(
              label: 'Python',
              value: cfg.pythonVersion ?? 'default',
            ),
            InspectorEntry(
              label: 'External data',
              value: cfg.copyExternalData ? 'copy' : 'link',
            ),
            InspectorEntry(
              label: 'Warnings',
              value: cfg.showWarnings ? 'shown' : 'hidden',
              valueColor: cfg.showWarnings ? p.ok : p.muted,
            ),
            InspectorEntry(
              label: 'Auto-fit',
              value: cfg.autoFitOnOpen ? 'enabled' : 'manual',
              valueColor: cfg.autoFitOnOpen ? p.ok : p.muted,
            ),
          ],
        ),
        InspectorSectionData(
          id: 'workspace',
          title: 'WORKSPACE',
          entries: [
            InspectorEntry(
              label: 'Schema',
              value: 'v${_project.schemaVersion}',
            ),
            InspectorEntry(
              label: 'Created',
              value: '${_project.createdAt.toLocal()}',
            ),
          ],
        ),
      ],
    );
  }

  /// The inspector of a weights-only model: there are no nodes to select.
  Widget _weightsInspector(BuildContext context, String artifactId) {
    final p = context.pal;
    final entry = _models.entry(artifactId);
    final browser = _models.browser(artifactId);
    if (entry == null || browser == null) return const SizedBox.shrink();
    final (artifact, _) = entry;
    final ir = browser.ir;
    return InspectorPanel(
      targetBadge: 'Model',
      targetColor: p.accent,
      onClose: () => setState(() => _showRight = false),
      sections: [
        InspectorSectionData(
          id: 'model',
          title: 'MODEL PROPERTIES',
          entries: [
            InspectorEntry(label: 'Name', value: ir.name, mono: false),
            InspectorEntry(label: 'Format', value: formatName(artifact.format)),
            InspectorEntry(
              label: 'Kind',
              value: kindLabel(artifact.artifactKind),
            ),
            if (ir.framework case final framework?)
              InspectorEntry(
                label: 'Producer',
                value: '$framework ${ir.frameworkVersion ?? ''}'.trim(),
              ),
            InspectorEntry(
              label: 'Support',
              value: ir.supportLevel,
              valueColor: supportColor(p, ir.supportLevel),
            ),
            InspectorEntry(
              label: 'Tensors',
              value: formatCount(browser.catalog.tensors.length),
            ),
            InspectorEntry(
              label: 'Parameters',
              value: formatCount(browser.catalog.totalParameters),
            ),
            InspectorEntry(
              label: 'File size',
              value: formatBytes(artifact.sizeBytes),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statusBar(BuildContext context) {
    final p = context.pal;
    final modelCount = _models.modelsOf(_project.id)?.length ?? 0;

    return DrawTopBorder(
      color: p.border,
      child: Container(
        height: 24,
        color: p.panel,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            IconBtn(
              icon: Icons.view_sidebar_rounded,
              tooltip: _showLeft ? 'Hide Explorer' : 'Show Explorer',
              size: 20,
              iconSize: 13,
              color: _showLeft ? p.accent : p.muted,
              onClick: () => setState(() => _showLeft = !_showLeft),
            ),
            const SizedBox(width: 4),
            IconBtn(
              icon: Icons.settings_rounded,
              tooltip: 'Open Settings',
              size: 20,
              iconSize: 13,
              color: _activeTab == settingsTab ? p.accent : p.muted,
              onClick: () => _showTab(settingsTab),
            ),
            const StatusBarExtras(),
            const SizedBox(width: 12),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: p.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: T(
                      _project.name,
                      size: 11,
                      weight: FontWeight.w500,
                      color: p.text,
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: 10),
                  T(
                    '$modelCount model${modelCount == 1 ? '' : 's'}',
                    size: 11,
                    color: p.muted,
                  ),
                ],
              ),
            ),
            EnvStatus(projectId: _project.id),
            WorkerStatus(worker: widget.tasks.worker),
          ],
        ),
      ),
    );
  }
}

/// An open editor, as a pill on a tray: the one shown is a raised card in the page colour with its icon in the accent;
/// the others are flat with a wash on hover. Every tab is the same size chosen or not, and its close button shows for
/// the chosen tab and the one under the pointer. The Overview is icon only and cannot be closed.
class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelect,
    required this.onClose,
    required this.onMenu,
    this.iconOnly = false,
    this.status,
  });

  /// A dot before the name: a run that is going (the accent) or that failed.
  final Color? status;
  final String label;
  final IconData icon;
  final bool selected;
  final bool iconOnly;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return GestureDetector(
      onSecondaryTapDown: (e) => onMenu(e.globalPosition),
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: HoverBuilder(
          cursor: SystemMouseCursors.click,
          onTap: onSelect,
          builder: (context, hovered) {
            final showClose = !iconOnly && (selected || hovered);
            return Tooltip(
              message: label,
              waitDuration: const Duration(milliseconds: 600),
              child: Container(
                padding: EdgeInsets.only(
                  left: iconOnly ? 8 : 11,
                  right: iconOnly ? 8 : 5,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? p.bg
                      : hovered
                      ? p.hover
                      : null,
                  borderRadius: BorderRadius.circular(kRadiusControl),
                  border: Border.all(
                    color: selected ? p.border : Colors.transparent,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: p.dark ? 0.5 : 0.1,
                            ),
                            blurRadius: 2,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: selected ? p.accent : p.muted),
                    if (!iconOnly) ...[
                      if (status != null) ...[
                        const SizedBox(width: 7),
                        Container(
                          key: const ValueKey('tab-status'),
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: status,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                      const SizedBox(width: 7),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 170),
                        child: T(
                          label,
                          size: 12.5,
                          // One weight, so choosing a tab never resizes it.
                          weight: FontWeight.w500,
                          color: selected ? p.text : p.muted,
                          maxLines: 1,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Opacity(
                        opacity: showClose ? 1 : 0,
                        child: IgnorePointer(
                          ignoring: !showClose,
                          child: IconBtn(
                            tooltip: 'Close tab',
                            icon: Icons.close_rounded,
                            size: 20,
                            iconSize: 12,
                            color: p.muted,
                            onClick: onClose,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Solid draggable divider between workspace panes with accent hover feedback.
class _Handle extends StatefulWidget {
  const _Handle({required this.axis, required this.onDrag});

  final Axis axis;
  final ValueChanged<double> onDrag;

  @override
  State<_Handle> createState() => _HandleState();
}

class _HandleState extends State<_Handle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final horizontal = widget.axis == Axis.horizontal;
    final active = _hovered || _dragging;
    final stripColor = active
        ? Color.alphaBlend(p.accent.withValues(alpha: 0.42), p.panel)
        : p.border;

    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        supportedDevices: kDragDevices,
        onPanStart: (_) => setState(() => _dragging = true),
        onPanUpdate: (d) => widget.onDrag(horizontal ? d.delta.dx : d.delta.dy),
        onPanEnd: (_) => setState(() => _dragging = false),
        onPanCancel: () => setState(() => _dragging = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          width: horizontal ? 2 : null,
          height: horizontal ? null : 2,
          color: stripColor,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              opacity: active ? 1 : 0,
              child: Container(
                width: horizontal ? 1.5 : 28,
                height: horizontal ? 28 : 1.5,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks which kind of run a new preset is for, and what to call it.
class _NewPresetDialog extends StatefulWidget {
  const _NewPresetDialog({required this.presets, required this.projectId});

  final PresetsController presets;
  final String projectId;

  @override
  State<_NewPresetDialog> createState() => _NewPresetDialogState();
}

class _NewPresetDialogState extends State<_NewPresetDialog> {
  String _kind = 'train';
  String _name = '';
  String? _problem;
  bool _busy = false;

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final name = _name.trim();
    final message = await widget.presets.create(
      widget.projectId,
      _kind,
      name,
      defaultsFor(_kind),
    );
    if (!mounted) return;
    if (message == null) {
      Navigator.pop(
        context,
        widget.presets.preset(widget.projectId, _kind, name),
      );
    } else {
      setState(() {
        _busy = false;
        _problem = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ModalScaffold(
    title: 'New preset',
    width: 440,
    onClose: () => Navigator.pop(context),
    actions: [
      Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
      Btn(
        key: const ValueKey('preset-create'),
        label: _busy ? 'Making…' : 'Make preset',
        primary: true,
        onClick: _name.trim().isEmpty || _busy ? null : _make,
      ),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Labeled(
          'For',
          DropdownField<String>(
            key: const ValueKey('preset-kind'),
            value: _kind,
            items: [for (final (k, l) in presetKinds) (k, l)],
            onChanged: (v) => setState(() => _kind = v),
          ),
        ),
        Labeled(
          'Name',
          LineField(
            key: const ValueKey('preset-new-name'),
            value: _name,
            autofocus: true,
            onChanged: (v) => setState(() => _name = v),
          ),
          hint: 'Letters, digits, spaces, - and _.',
        ),
        if (_problem != null) NoteBox(_problem!, kind: NoteKind.error),
      ],
    ),
  );
}
