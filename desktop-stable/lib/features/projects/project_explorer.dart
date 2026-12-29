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
import '../../components/context_menu.dart';
import '../training/training_controller.dart';
import 'explorer_target.dart';
import '../models/models_controller.dart';

enum _ExplorerViewMode { project, files }

/// Left side pane supporting Android Studio-style Project and Files tree views.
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

  @override
  State<ProjectExplorer> createState() => _ProjectExplorerState();
}

class _ProjectExplorerState extends State<ProjectExplorer> {
  final _filterController = TextEditingController();
  final Set<String> _expandedDirs = {};
  final Map<String, List<_FsNode>> _dirCache = {};

  _ExplorerViewMode _viewMode = _ExplorerViewMode.project;
  String _filter = '';
  bool _projectExpanded = true;
  bool _modelsExpanded = true;
  bool _datasetsExpanded = true;
  bool _runsExpanded = true;
  bool _trainingExpanded = true;
  bool _notebooksExpanded = true;

  @override
  void initState() {
    super.initState();
    _expandedDirs.add(widget.project.rootPath);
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
    if (_viewMode == _ExplorerViewMode.files) {
      setState(() {
        if (_expandedDirs.contains(widget.project.rootPath)) {
          _expandedDirs.clear();
        } else {
          _expandedDirs.add(widget.project.rootPath);
        }
      });
      return;
    }
    final expand = !_projectExpanded;
    setState(() {
      _projectExpanded = expand;
      _modelsExpanded = expand;
    });
  }

  void _refreshFiles() {
    setState(() => _dirCache.clear());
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
    ]),
    builder: (context, child) =>
        _MenuScope(menuFor: widget.menuFor, child: _build(context, child)),
  );

  Widget _build(BuildContext context, Widget? _) {
    final pal = context.pal;
    final allModels =
        widget.models.modelsOf(widget.project.id) ?? const <ModelEntry>[];
    final entries = [
      for (final entry in allModels)
        if (_matches(entry.$1.displayName)) entry,
    ];
    final importing = widget.models.importing.contains(widget.project.id);
    final rootExpanded = _viewMode == _ExplorerViewMode.files
        ? _expandedDirs.contains(widget.project.rootPath)
        : _projectExpanded;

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
                  _ExplorerViewMenu(
                    mode: _viewMode,
                    onSelected: (mode) => setState(() {
                      _viewMode = mode;
                      if (mode == _ExplorerViewMode.files) {
                        _dirCache.clear();
                        _expandedDirs.add(widget.project.rootPath);
                      }
                    }),
                  ),
                  const Spacer(),
                  if (_viewMode == _ExplorerViewMode.files)
                    IconBtn(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Refresh files',
                      size: 22,
                      iconSize: 13.5,
                      onClick: _refreshFiles,
                    )
                  else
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
                borderRadius: BorderRadius.circular(5),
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
                        hintText: _viewMode == _ExplorerViewMode.files
                            ? 'Filter files…'
                            : 'Filter workspace…',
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
              children: _viewMode == _ExplorerViewMode.project
                  ? _buildProjectTree(context, entries)
                  : _buildFilesTree(context, allModels),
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
    List<ModelEntry> entries,
  ) {
    final pal = context.pal;
    final showModelsFolder = _filter.isEmpty || entries.isNotEmpty;
    return [
      Tooltip(
        message: widget.project.rootPath,
        child: _TreeRow(
          depth: 0,
          target: const ProjectTarget(),
          label: widget.project.name,
          icon: _projectExpanded
              ? Icons.folder_open_rounded
              : Icons.folder_rounded,
          iconColor: pal.accent,
          bold: true,
          hasChildren: true,
          expanded: _projectExpanded,
          active: false,
          onTap: () => setState(() => _projectExpanded = !_projectExpanded),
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
            trailing: T('config', size: 10, color: pal.muted),
            onTap: widget.onOpenOverview,
          ),
        if (showModelsFolder)
          _TreeRow(
            depth: 1,
            target: const GroupTarget('models'),
            label: 'models',
            icon: _modelsExpanded
                ? Icons.folder_open_rounded
                : Icons.folder_rounded,
            hasChildren: true,
            expanded: _modelsExpanded,
            active: false,
            trailing: entries.isNotEmpty
                ? CountBadge(count: entries.length)
                : null,
            onTap: () => setState(() => _modelsExpanded = !_modelsExpanded),
          ),
        if (showModelsFolder && _modelsExpanded) ...[
          if (entries.isEmpty)
            _TreeRow(
              depth: 2,
              label: _filter.isNotEmpty
                  ? 'No matching models'
                  : 'No models — Import…',
              icon: _filter.isNotEmpty
                  ? Icons.search_off_rounded
                  : Icons.add_rounded,
              muted: true,
              active: false,
              onTap: _filter.isNotEmpty ? null : widget.onImportModel,
            )
          else
            for (final (artifact, model) in entries)
              _TreeRow(
                depth: 2,
                target: ModelTarget(artifact),
                label: artifact.displayName,
                icon: artifact.availabilityStatus == 'missing'
                    ? Icons.link_off_rounded
                    : artifact.artifactKind == 'weights_only'
                    ? Icons.data_array_rounded
                    : Icons.account_tree_rounded,
                iconColor: artifact.availabilityStatus == 'missing'
                    ? pal.err
                    : null,
                active: widget.activeTab == 'model:${artifact.id}',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (model.warnings.isNotEmpty) ...[
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 12,
                        color: pal.warn,
                      ),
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
        ],
        ..._group(
          context,
          label: 'datasets',
          icon: Icons.dataset_outlined,
          expanded: _datasetsExpanded,
          onToggle: () =>
              setState(() => _datasetsExpanded = !_datasetsExpanded),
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
        ),
        ..._group(
          context,
          label: 'notebooks',
          icon: Icons.menu_book_outlined,
          expanded: _notebooksExpanded,
          onToggle: () =>
              setState(() => _notebooksExpanded = !_notebooksExpanded),
          add: widget.onNewNotebook,
          addTooltip: 'New notebook',
          empty: 'No notebooks — New…',
          rows: [
            for (final path in _notebookFiles())
              if (_matches(p.basename(path)))
                _TreeRow(
                  depth: 2,
                  target: NotebookTarget(path),
                  label: p.basename(path),
                  icon: Icons.article_outlined,
                  active: widget.activeTab == 'notebook:$path',
                  onTap: () => widget.onOpenNotebook?.call(path),
                ),
          ],
          present: widget.onOpenNotebook != null,
        ),
        ..._group(
          context,
          label: 'training',
          icon: Icons.model_training_rounded,
          expanded: _trainingExpanded,
          onToggle: () =>
              setState(() => _trainingExpanded = !_trainingExpanded),
          add: widget.onNewTraining,
          addTooltip: 'New training run',
          empty: 'No runs — Train…',
          rows: [
            for (final r
                in widget.training?.runsOf(widget.project.id) ??
                    const <TrainingRun>[])
              if (_matches('${r.name} ${r.datasetName}'))
                _TreeRow(
                  depth: 2,
                  target: TrainingTarget(r),
                  label: r.name,
                  icon: switch (r.status) {
                    'completed' => Icons.check_circle_outline_rounded,
                    'running' => Icons.sync_rounded,
                    _ => Icons.error_outline_rounded,
                  },
                  iconColor: switch (r.status) {
                    'completed' => pal.ok,
                    'running' => pal.accent,
                    _ => pal.warn,
                  },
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
          ],
          present: widget.training != null,
        ),
        ..._group(
          context,
          label: 'evaluations',
          icon: Icons.bar_chart_rounded,
          expanded: _runsExpanded,
          onToggle: () => setState(() => _runsExpanded = !_runsExpanded),
          add: widget.onNewEvaluation,
          addTooltip: 'New evaluation',
          empty: 'No runs — Evaluate…',
          rows: [
            for (final r
                in widget.evaluations?.runsOf(widget.project.id) ??
                    const <EvaluationRun>[])
              if (_matches('${r.modelName} ${r.datasetName}'))
                _TreeRow(
                  depth: 2,
                  target: EvaluationTarget(r),
                  label: '${r.modelName} on ${r.datasetName}',
                  icon: switch (r.status) {
                    'completed' => Icons.check_circle_outline_rounded,
                    'running' => Icons.sync_rounded,
                    _ => Icons.error_outline_rounded,
                  },
                  iconColor: switch (r.status) {
                    'completed' => pal.ok,
                    'running' => pal.accent,
                    _ => pal.warn,
                  },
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
          ],
          present: widget.evaluations != null,
        ),
      ],
    ];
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
    required String label,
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
        depth: 1,
        target: GroupTarget(label),
        label: label,
        icon: expanded ? Icons.folder_open_rounded : Icons.folder_rounded,
        hasChildren: true,
        expanded: expanded,
        active: false,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rows.isNotEmpty) CountBadge(count: rows.length),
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
          _TreeRow(
            depth: 2,
            label: empty,
            icon: Icons.add_rounded,
            muted: true,
            active: false,
            onTap: add,
          )
        else
          ...rows,
    ];
  }

  List<Widget> _buildFilesTree(
    BuildContext context,
    List<ModelEntry> allModels,
  ) {
    final pal = context.pal;
    final rootPath = widget.project.rootPath;
    final rootExists = Directory(rootPath).existsSync();
    final rootExpanded = _expandedDirs.contains(rootPath);
    final widgets = <Widget>[
      Tooltip(
        message: rootPath,
        child: _TreeRow(
          depth: 0,
          target: const ProjectTarget(),
          label: widget.project.name,
          icon: rootExpanded ? Icons.folder_open_rounded : Icons.folder_rounded,
          iconColor: pal.accent,
          bold: true,
          hasChildren: rootExists,
          expanded: rootExpanded,
          active: false,
          onTap: rootExists
              ? () => setState(() {
                  if (!_expandedDirs.remove(rootPath)) {
                    _expandedDirs.add(rootPath);
                  }
                })
              : null,
        ),
      ),
    ];

    if (!rootExists) {
      widgets.add(
        const _TreeRow(
          depth: 1,
          label: 'Folder not found on disk',
          icon: Icons.folder_off_outlined,
          muted: true,
          active: false,
        ),
      );
      return widgets;
    }

    if (rootExpanded) {
      final childWidgets = _buildDirChildren(rootPath, 1, allModels);
      if (childWidgets.isEmpty) {
        widgets.add(
          _TreeRow(
            depth: 1,
            label: _filter.isNotEmpty ? 'No matching files' : 'Empty folder',
            icon: _filter.isNotEmpty
                ? Icons.search_off_rounded
                : Icons.folder_off_outlined,
            muted: true,
            active: false,
          ),
        );
      } else {
        widgets.addAll(childWidgets);
      }
    }
    return widgets;
  }

  List<Widget> _buildDirChildren(
    String dirPath,
    int depth,
    List<ModelEntry> allModels,
  ) {
    final pal = context.pal;
    final nodes = _readDir(dirPath);
    final widgets = <Widget>[];
    for (final node in nodes) {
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
            label: node.name,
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
          widgets.addAll(_buildDirChildren(node.path, depth + 1, allModels));
        }
      } else {
        if (!_matches(node.name)) continue;
        final matchedArtifact = _matchArtifact(node.path, allModels);
        final active = matchedArtifact != null
            ? widget.activeTab == 'model:${matchedArtifact.id}'
            : widget.activeTab == '$fileTabPrefix${node.path}';
        widgets.add(
          _TreeRow(
            depth: depth,
            target: matchedArtifact != null
                ? ModelTarget(matchedArtifact)
                : FileTarget(node.path, isDirectory: false),
            label: node.name,
            icon: _fileIcon(node.name),
            active: active,
            trailing: node.sizeBytes != null
                ? MonoText(
                    formatBytes(node.sizeBytes!),
                    size: 10,
                    color: pal.muted,
                  )
                : null,
            onTap: () {
              if (matchedArtifact != null) {
                widget.onOpenModel(matchedArtifact);
              } else {
                widget.onOpenFile(node.path);
              }
            },
          ),
        );
      }
    }
    return widgets;
  }

  Artifact? _matchArtifact(String filePath, List<ModelEntry> entries) {
    for (final (artifact, _) in entries) {
      // The artifact's uri is a file:// URI, so compare as paths.
      if (p.equals(Uri.parse(artifact.uri).toFilePath(), filePath)) {
        return artifact;
      }
    }
    return null;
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

class _ExplorerViewMenu extends StatelessWidget {
  const _ExplorerViewMenu({required this.mode, required this.onSelected});

  final _ExplorerViewMode mode;
  final ValueChanged<_ExplorerViewMode> onSelected;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (label, icon) = switch (mode) {
      _ExplorerViewMode.project => ('Project', Icons.dashboard_outlined),
      _ExplorerViewMode.files => ('Files', Icons.folder_outlined),
    };

    return Tooltip(
      message: 'Switch explorer view',
      child: PopupMenuButton<_ExplorerViewMode>(
        initialValue: mode,
        tooltip: '',
        offset: const Offset(0, 28),
        color: pal.panel,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: pal.border, width: 1),
        ),
        padding: EdgeInsets.zero,
        onSelected: onSelected,
        itemBuilder: (context) => [
          _menuItem(
            context,
            value: _ExplorerViewMode.project,
            icon: Icons.dashboard_outlined,
            title: 'Project',
            subtitle: 'Overview & workspace models',
            selected: mode == _ExplorerViewMode.project,
          ),
          _menuItem(
            context,
            value: _ExplorerViewMode.files,
            icon: Icons.folder_outlined,
            title: 'Files',
            subtitle: 'Project files & folders on disk',
            selected: mode == _ExplorerViewMode.files,
          ),
        ],
        child: HoverBuilder(
          cursor: SystemMouseCursors.click,
          builder: (context, hovered) => Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: hovered ? pal.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: hovered ? pal.border : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13.5, color: pal.accent),
                const SizedBox(width: 6),
                T(label, size: 12, weight: FontWeight.w600, color: pal.text),
                const SizedBox(width: 3),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: pal.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<_ExplorerViewMode> _menuItem(
    BuildContext context, {
    required _ExplorerViewMode value,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
  }) {
    final pal = context.pal;
    return PopupMenuItem<_ExplorerViewMode>(
      value: value,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 14, color: selected ? pal.accent : pal.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                T(
                  title,
                  size: 12,
                  weight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: pal.text,
                ),
                T(subtitle, size: 10.5, color: pal.muted),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 14,
            child: selected
                ? Icon(Icons.check_rounded, size: 14, color: pal.accent)
                : null,
          ),
        ],
      ),
    );
  }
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
                    ? Icon(
                        expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_right_rounded,
                        size: 13.5,
                        color: pal.muted,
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
