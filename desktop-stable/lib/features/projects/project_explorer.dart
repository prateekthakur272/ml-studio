import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../files/file_view.dart' show fileTabPrefix;
import '../models/model_list.dart' show formatBytes;
import '../datasets/datasets_controller.dart';
import '../evaluations/evaluation_list.dart' show headline;
import '../evaluations/evaluations_controller.dart';
import '../../app/app_services.dart';
import '../../components/context_menu.dart';
import '../packages/packages_controller.dart' show packagesTabPrefix;
import '../presets/presets_controller.dart';
import '../workflows/workflow_models.dart' show workflowTabPrefix;
import 'project_editor.dart' show projectEditorTab;
import '../workflows/workflows_controller.dart';
import '../training/training_controller.dart';
import 'explorer_target.dart';
import '../models/models_controller.dart';

/// The project's side pane: its real folders (`artifacts/`, `notebooks/`, `workflows/`), each holding tiles that open a panel of
/// the app instead of a raw file; files that make up one thing are one tile. The Python environment is one tile, and the
/// project's own settings and environment files are not shown. Everything else in the project folder is listed as it is.
class ProjectExplorer extends StatefulWidget {
  const ProjectExplorer({
    super.key,
    required this.project,
    required this.models,
    required this.activeTab,
    required this.overviewTabId,
    required this.onOpenOverview,
    required this.onOpenModel,
    required this.onOpenFile,
    required this.onImportModel,
    this.onOpenEnvironment,
    this.initialCollapsed = const [],
    this.initialExpandedDirs = const [],
    this.onLayoutChanged,
    this.onOpenProject,
    this.workflows,
    this.onOpenWorkflow,
    this.onNewWorkflow,
    this.presets,
    this.onOpenPreset,
    this.onNewPreset,
    this.datasets,
    this.evaluations,
    this.training,
    this.onOpenTraining,
    this.onNewTraining,
    this.onOpenNotebook,
    this.onNewNotebook,
    this.menuFor,
    this.onOpenDataset,
    this.onOpenRun,
    this.onAddDataset,
    this.onNewEvaluation,
  });

  final Project project;
  final ModelsController models;
  final String activeTab;
  final String overviewTabId;
  final VoidCallback onOpenOverview;
  final ValueChanged<Artifact> onOpenModel;

  /// Opens a read-only view of a file that is not an imported model.
  final ValueChanged<String> onOpenFile;
  final VoidCallback? onImportModel;

  /// Opens the Environment tab: the project's Python and its packages.
  final VoidCallback? onOpenEnvironment;

  /// Opens the project editor: the project row itself, as in a build system's navigator.
  final VoidCallback? onOpenProject;

  /// The project's workflows: a tile each, opening a panel; without this the folder is read as files.
  final WorkflowsController? workflows;
  final ValueChanged<String>? onOpenWorkflow;
  final VoidCallback? onNewWorkflow;

  /// The project's presets: a tile each, opening a panel; without this they are read as files.
  final PresetsController? presets;
  final ValueChanged<Preset>? onOpenPreset;
  final VoidCallback? onNewPreset;

  /// Datasets and evaluation runs, shown beside the models when given.
  final DatasetsController? datasets;
  final EvaluationsController? evaluations;

  /// Training runs, shown between the datasets and the evaluations when given.
  final TrainingController? training;
  final ValueChanged<TrainingRun>? onOpenTraining;
  final VoidCallback? onNewTraining;

  /// Notebooks in the project's `notebooks` folder, shown when these are given.
  final ValueChanged<String>? onOpenNotebook;
  final VoidCallback? onNewNotebook;

  /// What the right-click menu of a row offers. No menu when null.
  final List<MenuAction?> Function(ExplorerTarget target)? menuFor;
  final ValueChanged<Dataset>? onOpenDataset;
  final ValueChanged<EvaluationRun>? onOpenRun;
  final VoidCallback? onAddDataset;
  final VoidCallback? onNewEvaluation;

  /// How the tree was left last time: the folded groups and the open folders. [onLayoutChanged] is told of each
  /// change (folded groups, open folders).
  final List<String> initialCollapsed;
  final List<String> initialExpandedDirs;
  final void Function(List<String> collapsed, List<String> expandedDirs)?
  onLayoutChanged;

  @override
  State<ProjectExplorer> createState() => _ProjectExplorerState();
}

class _ProjectExplorerState extends State<ProjectExplorer> {
  final _filterController = TextEditingController();
  final Set<String> _expandedDirs = {};
  final Map<String, List<_FsNode>> _dirCache = {};

  String _filter = '';
  bool _projectExpanded = true;
  bool _artifactsExpanded = true;
  bool _modelsExpanded = true;
  bool _weightsExpanded = true;
  bool _workflowsExpanded = true;
  bool _presetsExpanded = true;
  bool _allRunsExpanded = true;
  bool _datasetsExpanded = true;
  bool _runsExpanded = true;
  bool _trainingExpanded = true;
  bool _notebooksExpanded = true;

  @override
  void initState() {
    super.initState();
    _expandedDirs
      ..add(widget.project.rootPath)
      ..addAll(widget.initialExpandedDirs);
    _applyCollapsed(widget.initialCollapsed);
    _lastLayout = _layoutKey();
  }

  /// The groups of the tree and whether each is open, by name.
  Map<String, bool> get _groups => {
    'project': _projectExpanded,
    'artifacts': _artifactsExpanded,
    'models': _modelsExpanded,
    'weights': _weightsExpanded,
    'workflows': _workflowsExpanded,
    'presets': _presetsExpanded,
    'allRuns': _allRunsExpanded,
    'datasets': _datasetsExpanded,
    'runs': _runsExpanded,
    'training': _trainingExpanded,
    'notebooks': _notebooksExpanded,
  };

  void _applyCollapsed(List<String> names) {
    bool open(String name) => !names.contains(name);
    _projectExpanded = open('project');
    _artifactsExpanded = open('artifacts');
    _modelsExpanded = open('models');
    _weightsExpanded = open('weights');
    _workflowsExpanded = open('workflows');
    _presetsExpanded = open('presets');
    _allRunsExpanded = open('allRuns');
    _datasetsExpanded = open('datasets');
    _runsExpanded = open('runs');
    _trainingExpanded = open('training');
    _notebooksExpanded = open('notebooks');
  }

  String _lastLayout = '';

  String _layoutKey() {
    final dirs = _expandedDirs.toList()..sort();
    return '${_groups.entries.where((e) => !e.value).map((e) => e.key).join(',')}|${dirs.join(',')}';
  }

  /// Every change of the tree goes through setState, so it is noticed there.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final key = _layoutKey();
    if (key == _lastLayout) return;
    _lastLayout = key;
    final callback = widget.onLayoutChanged;
    if (callback == null) return;
    callback([
      for (final e in _groups.entries)
        if (!e.value) e.key,
    ], (_expandedDirs.toList()..sort()));
  }

  @override
  void didUpdateWidget(ProjectExplorer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project.id != widget.project.id ||
        oldWidget.project.rootPath != widget.project.rootPath) {
      _dirCache.clear();
      _expandedDirs
        ..clear()
        ..add(widget.project.rootPath);
    }
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  bool _matches(String label) =>
      _filter.isEmpty || label.toLowerCase().contains(_filter);

  void _toggleAll() {
    final expand = !_projectExpanded;
    setState(() {
      _projectExpanded = expand;
      _artifactsExpanded = expand;
      _modelsExpanded = expand;
      _weightsExpanded = expand;
      _workflowsExpanded = expand;
      _allRunsExpanded = expand;
    });
  }

  List<_FsNode> _readDir(String path) {
    final cached = _dirCache[path];
    if (cached != null) return cached;
    final dir = Directory(path);
    if (!dir.existsSync()) {
      _dirCache[path] = const [];
      return const [];
    }
    final items = <_FsNode>[];
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        try {
          final isDir = entity is Directory;
          final size = entity is File ? entity.lengthSync() : null;
          items.add(
            _FsNode(
              path: entity.path,
              name: p.basename(entity.path),
              isDir: isDir,
              sizeBytes: size,
            ),
          );
        } on FileSystemException {
          // Skip transient or unreadable entries cleanly.
        }
      }
    } on FileSystemException {
      // Unreadable directories stay empty.
    }
    items.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _dirCache[path] = items;
    return items;
  }

  bool _dirMatchesFilter(String dirPath, {int depth = 0}) {
    if (_filter.isEmpty) return true;
    if (_matches(p.basename(dirPath))) return true;
    if (depth >= 4) return false;
    for (final child in _readDir(dirPath)) {
      if (_matches(child.name)) return true;
      if (child.isDir && _dirMatchesFilter(child.path, depth: depth + 1)) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.models,
      ?widget.datasets,
      ?widget.evaluations,
      ?widget.training,
      ?widget.workflows,
      ?widget.presets,
    ]),
    builder: (context, child) =>
        _MenuScope(menuFor: widget.menuFor, child: _build(context, child)),
  );

  Widget _build(BuildContext context, Widget? _) {
    final pal = context.pal;
    final allModels =
        widget.models.modelsOf(widget.project.id) ?? const <ModelEntry>[];
    final importing = widget.models.importing.contains(widget.project.id);
    final rootExpanded = _projectExpanded;

    return Container(
      color: pal.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DrawBottomBorder(
            color: pal.border,
            child: Container(
              height: 36,
              color: pal.panel,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  T(
                    'Project',
                    size: 11,
                    weight: FontWeight.w600,
                    color: pal.muted,
                    letterSpacing: 0.4,
                  ),
                  const Spacer(),
                  IconBtn(
                    icon: Icons.add_rounded,
                    tooltip: 'Import model',
                    size: 22,
                    iconSize: 14,
                    onClick: widget.onImportModel,
                  ),
                  const SizedBox(width: 2),
                  IconBtn(
                    icon: rootExpanded
                        ? Icons.unfold_less_rounded
                        : Icons.unfold_more_rounded,
                    tooltip: rootExpanded ? 'Collapse tree' : 'Expand tree',
                    size: 22,
                    iconSize: 13.5,
                    onClick: _toggleAll,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Container(
              height: 26,
              decoration: BoxDecoration(
                color: pal.field,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: _filter.isNotEmpty
                      ? pal.accent.withValues(alpha: 0.5)
                      : pal.border,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Icon(Icons.search_rounded, size: 12.5, color: pal.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _filterController,
                      style: TextStyle(fontSize: 11.5, color: pal.text),
                      onChanged: (v) =>
                          setState(() => _filter = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Filter project…',
                        hintStyle: TextStyle(fontSize: 11.5, color: pal.muted),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (_filter.isNotEmpty)
                    IconBtn(
                      tooltip: 'Clear filter',
                      icon: Icons.close_rounded,
                      size: 20,
                      iconSize: 11,
                      onClick: () {
                        _filterController.clear();
                        setState(() => _filter = '');
                      },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: _buildProjectTree(context, allModels),
            ),
          ),
          DrawTopBorder(
            color: pal.border,
            child: Container(
              color: pal.panel,
              padding: const EdgeInsets.all(8),
              child: Btn(
                label: importing ? 'Importing…' : 'Import model',
                icon: Icons.file_open_outlined,
                primary: true,
                height: 30,
                fontSize: 12,
                onClick: widget.onImportModel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildProjectTree(
    BuildContext context,
    List<ModelEntry> allModels,
  ) {
    final pal = context.pal;
    final models = [
      for (final e in allModels)
        if (e.$1.artifactKind != 'weights_only' && _matches(e.$1.displayName))
          e,
    ];
    final weights = [
      for (final e in allModels)
        if (e.$1.artifactKind == 'weights_only' && _matches(e.$1.displayName))
          e,
    ];
    final services = AppServices.of(context);
    return [
      Tooltip(
        message: widget.project.rootPath,
        child: _TreeRow(
          depth: 0,
          target: const ProjectTarget(),
          label: '${widget.project.name}/',
          icon: _projectExpanded
              ? Icons.folder_open_rounded
              : Icons.folder_rounded,
          iconColor: pal.accent,
          bold: true,
          hasChildren: true,
          expanded: _projectExpanded,
          active: widget.activeTab == projectEditorTab,
          // Clicking the project opens its editor; the arrow folds the tree.
          onTap:
              widget.onOpenProject ??
              () => setState(() => _projectExpanded = !_projectExpanded),
          onToggle: widget.onOpenProject == null
              ? null
              : () => setState(() => _projectExpanded = !_projectExpanded),
        ),
      ),
      if (_projectExpanded) ...[
        if (_matches('overview'))
          _TreeRow(
            depth: 1,
            target: const OverviewTarget(),
            label: 'Overview',
            icon: Icons.dashboard_outlined,
            active: widget.activeTab == widget.overviewTabId,
            onTap: widget.onOpenOverview,
          ),
        // The Python environment: its folder and files (`.venv`, `pyproject.toml`, `uv.lock`...) are one tile.
        if (widget.onOpenEnvironment != null && _matches('environment'))
          ListenableBuilder(
            listenable: services.envActivity,
            builder: (context, _) => _TreeRow(
              depth: 1,
              target: const EnvironmentTarget(),
              label: 'Environment',
              icon: Icons.inventory_2_outlined,
              active:
                  widget.activeTab == '$packagesTabPrefix${widget.project.id}',
              trailing: services.envActivity.isBusy(widget.project.id)
                  ? SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: pal.accent,
                      ),
                    )
                  : null,
              onTap: widget.onOpenEnvironment,
            ),
          ),
        ..._buildArtifacts(context, models, weights),
        ..._buildDatasets(context),
        ..._buildNotebooks(context),
        ..._buildWorkflows(context),
        ..._buildRuns(context),
        ..._buildOthers(context),
      ],
    ];
  }

  /// `artifacts/` with the `models/` and `weights/` it holds: one tile per model or weights file, whatever files go with it.
  List<Widget> _buildArtifacts(
    BuildContext context,
    List<ModelEntry> models,
    List<ModelEntry> weights,
  ) {
    final pal = context.pal;
    if (_filter.isNotEmpty && models.isEmpty && weights.isEmpty) {
      return const [];
    }
    List<Widget> tiles(List<ModelEntry> entries) => [
      for (final (artifact, model) in entries)
        _TreeRow(
          depth: 3,
          target: ModelTarget(artifact),
          label: artifact.displayName,
          icon: artifact.availabilityStatus == 'missing'
              ? Icons.link_off_rounded
              : artifact.artifactKind == 'weights_only'
              ? Icons.data_array_rounded
              : Icons.account_tree_rounded,
          iconColor: artifact.availabilityStatus == 'missing' ? pal.err : null,
          active: widget.activeTab == 'model:${artifact.id}',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (model.warnings.isNotEmpty) ...[
                Icon(Icons.warning_amber_rounded, size: 12, color: pal.warn),
                const SizedBox(width: 4),
              ],
              MonoText(
                artifact.artifactKind == 'weights_only'
                    ? 'weights'
                    : '${model.nodeCount}n',
                size: 10,
                color: pal.muted,
              ),
            ],
          ),
          onTap: artifact.availabilityStatus == 'missing'
              ? null
              : () => widget.onOpenModel(artifact),
        ),
    ];
    return [
      _TreeRow(
        depth: 1,
        target: const GroupTarget('artifacts'),
        label: 'artifacts/',
        icon: _artifactsExpanded
            ? Icons.folder_open_rounded
            : Icons.folder_rounded,
        hasChildren: true,
        expanded: _artifactsExpanded,
        active: false,
        onTap: () => setState(() => _artifactsExpanded = !_artifactsExpanded),
      ),
      if (_artifactsExpanded) ...[
        ..._group(
          context,
          depth: 2,
          label: 'models/',
          kind: 'models',
          icon: Icons.folder_rounded,
          expanded: _modelsExpanded,
          onToggle: () => setState(() => _modelsExpanded = !_modelsExpanded),
          add: widget.onImportModel,
          addTooltip: 'Import model',
          empty: 'No models — Import…',
          rows: tiles(models),
          present: true,
        ),
        ..._group(
          context,
          depth: 2,
          label: 'weights/',
          kind: 'weights',
          icon: Icons.folder_rounded,
          expanded: _weightsExpanded,
          onToggle: () => setState(() => _weightsExpanded = !_weightsExpanded),
          add: widget.onImportModel,
          addTooltip: 'Import weights',
          empty: 'No weights — Import…',
          rows: tiles(weights),
          present: true,
        ),
      ],
    ];
  }

  /// Datasets are mounted from where they are, not kept in the project: a group of their own, by their names.
  List<Widget> _buildDatasets(BuildContext context) {
    final pal = context.pal;
    return _group(
      context,
      label: 'datasets/',
      kind: 'datasets',
      icon: Icons.folder_rounded,
      expanded: _datasetsExpanded,
      onToggle: () => setState(() => _datasetsExpanded = !_datasetsExpanded),
      add: widget.onAddDataset,
      addTooltip: 'Add dataset',
      empty: 'No datasets — Add…',
      rows: [
        for (final d
            in widget.datasets?.datasetsOf(widget.project.id) ??
                const <Dataset>[])
          if (_matches(d.name))
            _TreeRow(
              depth: 2,
              target: DatasetTarget(d),
              label: d.name,
              icon: Icons.table_chart_outlined,
              active: widget.activeTab == 'dataset:${d.id}',
              trailing: MonoText(
                _short(d.sampleCount),
                size: 10,
                color: pal.muted,
              ),
              onTap: () => widget.onOpenDataset?.call(d),
            ),
      ],
      present: widget.datasets != null,
    );
  }

  List<Widget> _buildNotebooks(BuildContext context) => _group(
    context,
    label: 'notebooks/',
    kind: 'notebooks',
    icon: Icons.folder_rounded,
    expanded: _notebooksExpanded,
    onToggle: () => setState(() => _notebooksExpanded = !_notebooksExpanded),
    add: widget.onNewNotebook,
    addTooltip: 'New notebook',
    empty: 'No notebooks — New…',
    rows: [
      for (final path in _notebookFiles())
        if (_matches(p.basename(path)))
          _TreeRow(
            depth: 2,
            target: NotebookTarget(path),
            // The notebook, not its file name.
            label: p.basenameWithoutExtension(path),
            icon: Icons.article_outlined,
            active: widget.activeTab == 'notebook:$path',
            onTap: () => widget.onOpenNotebook?.call(path),
          ),
    ],
    present: widget.onOpenNotebook != null,
  );

  /// `workflows/`: one tile per workflow, opening its panel; its presets under `presets/` (opened read-only: there is no
  /// preset editor yet).
  List<Widget> _buildWorkflows(BuildContext context) {
    final folder = p.join(widget.project.rootPath, 'workflows');
    final controller = widget.workflows;
    // The workflows the controller read (so a file it could not read is not a tile), else the files of the folder.
    final names = controller != null
        ? [for (final w in controller.workflowsOf(widget.project.id)) w.name]
        : [for (final f in _jsonFiles(folder)) p.basenameWithoutExtension(f)];
    // The presets the controller read, else the files of the folder.
    final presets = <(String, String, Preset?)>[];
    final presetController = widget.presets;
    if (presetController != null) {
      for (final preset in presetController.presetsOf(widget.project.id)) {
        presets.add((preset.kind, preset.name, preset));
      }
    } else {
      final presetRoot = Directory(p.join(folder, 'presets'));
      if (presetRoot.existsSync()) {
        try {
          for (final kind in presetRoot.listSync(followLinks: false)) {
            if (kind is! Directory) continue;
            for (final file in _jsonFiles(kind.path)) {
              presets.add((
                p.basename(kind.path),
                p.basenameWithoutExtension(file),
                null,
              ));
            }
          }
        } on FileSystemException {
          // Unreadable presets are left out.
        }
      }
    }
    if (names.isEmpty && presets.isEmpty && controller == null) {
      return const [];
    }
    Widget presetTile(String kind, String name, Preset? preset) => _TreeRow(
      depth: 3,
      target: PresetTarget(kind, name),
      label: '$kind · $name',
      icon: Icons.tune_rounded,
      active: widget.activeTab == '$presetTabPrefix$kind/$name',
      onTap: () {
        if (preset != null && widget.onOpenPreset != null) {
          widget.onOpenPreset!(preset);
        } else {
          widget.onOpenFile(p.join(folder, 'presets', kind, '$name.json'));
        }
      },
    );
    return [
      ..._group(
        context,
        label: 'workflows/',
        kind: 'workflows',
        icon: Icons.folder_rounded,
        expanded: _workflowsExpanded,
        onToggle: () =>
            setState(() => _workflowsExpanded = !_workflowsExpanded),
        add: widget.onNewWorkflow,
        addTooltip: 'New workflow',
        empty: widget.onNewWorkflow == null ? '' : 'No workflows — New…',
        rows: [
          for (final name in names)
            if (_matches(name))
              _TreeRow(
                depth: 2,
                target: WorkflowTarget(name),
                label: name,
                icon: Icons.account_tree_outlined,
                active: widget.activeTab == '$workflowTabPrefix$name',
                onTap: () {
                  if (widget.onOpenWorkflow != null) {
                    widget.onOpenWorkflow!(name);
                  } else {
                    widget.onOpenFile(p.join(folder, '$name.json'));
                  }
                },
              ),
        ],
        present: true,
      ),
      if (_workflowsExpanded &&
          (presets.isNotEmpty || widget.onNewPreset != null) &&
          _filter.isEmpty) ...[
        _TreeRow(
          depth: 2,
          target: const GroupTarget('presets'),
          label: 'presets/',
          icon: _presetsExpanded
              ? Icons.folder_open_rounded
              : Icons.folder_rounded,
          hasChildren: true,
          expanded: _presetsExpanded,
          active: false,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (presets.isNotEmpty) CountBadge(count: presets.length),
              if (widget.onNewPreset != null)
                IconBtn(
                  icon: Icons.add_rounded,
                  tooltip: 'New preset',
                  size: 20,
                  iconSize: 13,
                  onClick: widget.onNewPreset,
                ),
            ],
          ),
          onTap: () => setState(() => _presetsExpanded = !_presetsExpanded),
        ),
        if (_presetsExpanded)
          for (final (kind, name, preset) in presets)
            presetTile(kind, name, preset),
      ],
    ];
  }

  /// Training and evaluation runs: the app keeps them, not the project folder, so they sit under their own `runs/`.
  List<Widget> _buildRuns(BuildContext context) {
    final pal = context.pal;
    if (widget.training == null && widget.evaluations == null) return const [];
    final training = [
      for (final r
          in widget.training?.runsOf(widget.project.id) ??
              const <TrainingRun>[])
        if (_matches('${r.name} ${r.datasetName}'))
          _TreeRow(
            depth: 3,
            target: TrainingTarget(r),
            label: r.name,
            icon: _statusIcon(r.status),
            iconColor: _statusColor(pal, r.status),
            active: widget.activeTab == '$trainingTabPrefix${r.id}',
            trailing: r.bestValAcc == null
                ? null
                : MonoText(
                    '${(r.bestValAcc! * 100).toStringAsFixed(1)}%',
                    size: 10,
                    color: pal.muted,
                  ),
            onTap: () => widget.onOpenTraining?.call(r),
          ),
    ];
    final evaluations = [
      for (final r
          in widget.evaluations?.runsOf(widget.project.id) ??
              const <EvaluationRun>[])
        if (_matches('${r.modelName} ${r.datasetName}'))
          _TreeRow(
            depth: 3,
            target: EvaluationTarget(r),
            label: '${r.modelName} on ${r.datasetName}',
            icon: _statusIcon(r.status),
            iconColor: _statusColor(pal, r.status),
            active: widget.activeTab == 'run:${r.id}',
            trailing: r.status == 'completed'
                ? MonoText(
                    headline(r).replaceAll(RegExp(r'^\S+ '), ''),
                    size: 10,
                    color: pal.muted,
                  )
                : null,
            onTap: r.status == 'completed'
                ? () => widget.onOpenRun?.call(r)
                : null,
          ),
    ];
    if (_filter.isNotEmpty && training.isEmpty && evaluations.isEmpty) {
      return const [];
    }
    return [
      _TreeRow(
        depth: 1,
        target: const GroupTarget('runs'),
        label: 'runs/',
        icon: _allRunsExpanded
            ? Icons.folder_open_rounded
            : Icons.folder_rounded,
        hasChildren: true,
        expanded: _allRunsExpanded,
        active: false,
        onTap: () => setState(() => _allRunsExpanded = !_allRunsExpanded),
      ),
      if (_allRunsExpanded) ...[
        if (widget.training != null)
          ..._group(
            context,
            depth: 2,
            label: 'training/',
            kind: 'training',
            icon: Icons.folder_rounded,
            expanded: _trainingExpanded,
            onToggle: () =>
                setState(() => _trainingExpanded = !_trainingExpanded),
            add: widget.onNewTraining,
            addTooltip: 'New training run',
            empty: 'No runs — Train…',
            rows: training,
            present: true,
          ),
        if (widget.evaluations != null)
          ..._group(
            context,
            depth: 2,
            label: 'evaluations/',
            kind: 'evaluations',
            icon: Icons.folder_rounded,
            expanded: _runsExpanded,
            onToggle: () => setState(() => _runsExpanded = !_runsExpanded),
            add: widget.onNewEvaluation,
            addTooltip: 'New evaluation',
            empty: 'No runs — Evaluate…',
            rows: evaluations,
            present: true,
          ),
      ],
    ];
  }

  static IconData _statusIcon(String status) => switch (status) {
    'completed' => Icons.check_circle_outline_rounded,
    'running' => Icons.sync_rounded,
    _ => Icons.error_outline_rounded,
  };

  static Color _statusColor(Pal pal, String status) => switch (status) {
    'completed' => pal.ok,
    'running' => pal.accent,
    _ => pal.warn,
  };

  /// What else is in the project's folder, as it is: the person's own files and folders. What the app manages (above) and
  /// what it keeps out of sight (the Python environment's files, the project settings, version control) are left out.
  List<Widget> _buildOthers(BuildContext context) {
    final widgets = <Widget>[];
    for (final node in _readDir(widget.project.rootPath)) {
      if (_isManaged(node.name)) continue;
      if (node.isDir) {
        if (_filter.isNotEmpty && !_dirMatchesFilter(node.path)) continue;
        final expanded =
            _expandedDirs.contains(node.path) || _filter.isNotEmpty;
        widgets.add(
          _TreeRow(
            depth: 1,
            target: FileTarget(node.path, isDirectory: true),
            label: '${node.name}/',
            icon: expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
            hasChildren: true,
            expanded: expanded,
            active: false,
            onTap: () => setState(() {
              if (!_expandedDirs.remove(node.path)) {
                _expandedDirs.add(node.path);
              }
            }),
          ),
        );
        if (expanded) widgets.addAll(_buildDirChildren(node.path, 2));
      } else if (_matches(node.name)) {
        widgets.add(_fileRow(node, 1));
      }
    }
    return widgets;
  }

  /// Names in the project folder that are the app's: tiles above stand for some, the rest are not shown.
  static const _managed = {
    'artifacts',
    'notebooks',
    'workflows',
    'projectspec.json',
    'pyproject.toml',
    'uv.toml',
    'uv.lock',
    '.venv',
    '.gitignore',
    '.git',
    '__pycache__',
    '.ipynb_checkpoints',
    '.DS_Store',
  };

  static bool _isManaged(String name) => _managed.contains(name);

  /// The `.json` files of a folder, by name.
  List<String> _jsonFiles(String folder) {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    try {
      return [
        for (final entity in dir.listSync(followLinks: false))
          if (entity is File && entity.path.toLowerCase().endsWith('.json'))
            entity.path,
      ]..sort((a, b) => p.basename(a).compareTo(p.basename(b)));
    } on FileSystemException {
      return const [];
    }
  }

  /// The notebooks of the project: files ending in `.ipynb` in its
  /// `notebooks` folder, by name.
  List<String> _notebookFiles() {
    final folder = Directory(p.join(widget.project.rootPath, 'notebooks'));
    if (!folder.existsSync()) return const [];
    try {
      return [
        for (final entity in folder.listSync(followLinks: false))
          if (entity is File && entity.path.toLowerCase().endsWith('.ipynb'))
            entity.path,
      ]..sort((a, b) => p.basename(a).compareTo(p.basename(b)));
    } on FileSystemException {
      return const [];
    }
  }

  /// 1,234 as `1.2k`, so a count fits the narrow tree.
  static String _short(int n) => n >= 10000
      ? '${(n / 1000).round()}k'
      : n >= 1000
      ? '${(n / 1000).toStringAsFixed(1)}k'
      : '$n';

  /// A folder row with a count and a plus, and its rows (or a hint to add).
  List<Widget> _group(
    BuildContext context, {
    int depth = 1,
    required String label,
    required String kind,
    required IconData icon,
    required bool expanded,
    required VoidCallback onToggle,
    required VoidCallback? add,
    required String addTooltip,
    required String empty,
    required List<Widget> rows,
    required bool present,
  }) {
    if (!present || (_filter.isNotEmpty && rows.isEmpty)) return const [];
    return [
      _TreeRow(
        depth: depth,
        target: GroupTarget(kind),
        label: label,
        icon: expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
        hasChildren: true,
        expanded: expanded,
        active: false,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rows.isNotEmpty) CountBadge(count: rows.length),
            if (add != null)
              IconBtn(
                icon: Icons.add_rounded,
                tooltip: addTooltip,
                size: 20,
                iconSize: 13,
                onClick: add,
              ),
          ],
        ),
        onTap: onToggle,
      ),
      if (expanded)
        if (rows.isEmpty)
          if (empty.isNotEmpty) ...[
            _TreeRow(
              depth: depth + 1,
              label: empty,
              icon: Icons.add_rounded,
              muted: true,
              active: false,
              onTap: add,
            ),
          ] else
            ...const []
        else
          ...rows,
    ];
  }

  /// The rows inside one of the person's own folders, as they are on disk.
  List<Widget> _buildDirChildren(String dirPath, int depth) {
    final widgets = <Widget>[];
    for (final node in _readDir(dirPath)) {
      if (node.name == '.DS_Store' || node.name == '__pycache__') continue;
      if (node.isDir) {
        if (_filter.isNotEmpty && !_dirMatchesFilter(node.path, depth: depth)) {
          continue;
        }
        final expanded =
            _expandedDirs.contains(node.path) || _filter.isNotEmpty;
        widgets.add(
          _TreeRow(
            depth: depth,
            target: FileTarget(node.path, isDirectory: true),
            label: '${node.name}/',
            icon: expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
            hasChildren: true,
            expanded: expanded,
            active: false,
            onTap: () => setState(() {
              if (!_expandedDirs.remove(node.path)) {
                _expandedDirs.add(node.path);
              }
            }),
          ),
        );
        if (expanded && depth < 6) {
          widgets.addAll(_buildDirChildren(node.path, depth + 1));
        }
      } else if (_matches(node.name)) {
        widgets.add(_fileRow(node, depth));
      }
    }
    return widgets;
  }

  Widget _fileRow(_FsNode node, int depth) {
    final pal = context.pal;
    return _TreeRow(
      depth: depth,
      target: FileTarget(node.path, isDirectory: false),
      label: node.name,
      icon: _fileIcon(node.name),
      active: widget.activeTab == '$fileTabPrefix${node.path}',
      trailing: node.sizeBytes != null
          ? MonoText(formatBytes(node.sizeBytes!), size: 10, color: pal.muted)
          : null,
      onTap: () => widget.onOpenFile(node.path),
    );
  }

  IconData _fileIcon(String name) => switch (p.extension(name).toLowerCase()) {
    '.onnx' || '.tflite' => Icons.account_tree_rounded,
    '.pt' ||
    '.pth' ||
    '.bin' ||
    '.safetensors' ||
    '.gguf' ||
    '.npy' ||
    '.npz' => Icons.data_array_rounded,
    '.json' || '.yaml' || '.yml' || '.toml' => Icons.data_object_rounded,
    '.md' || '.txt' || '.log' => Icons.description_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

class _FsNode {
  const _FsNode({
    required this.path,
    required this.name,
    required this.isDir,
    this.sizeBytes,
  });

  final String path;
  final String name;
  final bool isDir;
  final int? sizeBytes;
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.depth,
    required this.label,
    required this.icon,
    required this.active,
    this.iconColor,
    this.trailing,
    this.hasChildren = false,
    this.expanded = false,
    this.bold = false,
    this.muted = false,
    this.onTap,
    this.onToggle,
    this.target,
  });

  final int depth;
  final String label;
  final IconData icon;
  final Color? iconColor;
  final Widget? trailing;
  final bool hasChildren;
  final bool expanded;
  final bool bold;
  final bool muted;
  final bool active;
  final VoidCallback? onTap;

  /// Folds or unfolds the row, when that is not what a click does.
  final VoidCallback? onToggle;

  /// What a right click on this row is about; none, no menu.
  final ExplorerTarget? target;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final menuFor = _MenuScope.of(context);
    final target = this.target;
    return HoverBuilder(
      onSecondaryTapUp: target == null || menuFor == null
          ? null
          : (details) => showContextMenu(
              context,
              details.globalPosition,
              menuFor(target),
              title: label,
              titleIcon: icon,
            ),
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: onTap,
      builder: (context, hovered) {
        final bg = active
            ? pal.bg
            : (hovered && onTap != null
                  ? pal.hover.withValues(alpha: 0.7)
                  : Colors.transparent);
        final textColor = active
            ? pal.text
            : (muted ? pal.muted : (bold ? pal.text : pal.muted));
        final resolvedIconColor =
            iconColor ?? (active ? pal.accent : pal.muted);

        return Container(
          height: 28,
          padding: const EdgeInsets.only(left: 6, right: 8),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: active ? pal.accent : Colors.transparent,
                width: 2,
              ),
              top: BorderSide(
                color: active ? pal.border : Colors.transparent,
                width: 1,
              ),
              bottom: BorderSide(
                color: active ? pal.border : Colors.transparent,
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              for (var i = 0; i < depth; i++)
                SizedBox(
                  width: 14,
                  child: Center(
                    child: Container(
                      width: 1,
                      height: double.infinity,
                      color: pal.border.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              SizedBox(
                width: 14,
                child: hasChildren
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onToggle,
                        child: Icon(
                          expanded
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.keyboard_arrow_right_rounded,
                          size: 13.5,
                          color: pal.muted,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 2),
              Icon(icon, size: 13.5, color: resolvedIconColor),
              const SizedBox(width: 6),
              Expanded(
                child: T(
                  label,
                  size: 12,
                  weight: active || bold ? FontWeight.w600 : FontWeight.w500,
                  color: textColor,
                  maxLines: 1,
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        );
      },
    );
  }
}

/// Gives rows the function that says what their menu offers.
class _MenuScope extends InheritedWidget {
  const _MenuScope({required this.menuFor, required super.child});

  final List<MenuAction?> Function(ExplorerTarget target)? menuFor;

  static List<MenuAction?> Function(ExplorerTarget target)? of(
    BuildContext context,
  ) => context.dependOnInheritedWidgetOfExactType<_MenuScope>()?.menuFor;

  @override
  bool updateShouldNotify(_MenuScope old) => menuFor != old.menuFor;
}
