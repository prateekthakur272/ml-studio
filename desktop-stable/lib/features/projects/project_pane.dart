import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/context_menu.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../datasets/datasets_controller.dart';
import '../evaluations/evaluation_list.dart' show headline;
import '../evaluations/evaluations_controller.dart';
import '../models/model_formats.dart' show formatName;
import '../models/model_list.dart' show formatBytes;
import '../models/models_controller.dart';
import '../packages/packages_controller.dart' show packagesTabPrefix;
import '../presets/presets_controller.dart';
import '../training/training_controller.dart';
import '../workflows/workflow_models.dart' show workflowTabPrefix;
import '../workflows/workflows_controller.dart';
import 'explorer_target.dart';
import 'project_editor.dart' show projectEditorTab;

/// The groups of the pane, by the name the saved state keeps them under (the ones that are folded).
const paneGroups = [
  'data',
  'models',
  'experiments',
  'automations',
  'notebooks',
];

/// The project's side pane: what is in the project, by what each thing is, and not where it is stored. A group each for
/// the data, the models, the experiments (training and evaluation runs), the automations (workflows and presets) and the
/// notebooks, each with its own "+"; what is running is lifted into a strip at the top. A row says what the thing is in a
/// line under its name. There are no folder names, no file extensions and no raw files: the project's folder is for the
/// file manager.
class ProjectPane extends StatefulWidget {
  const ProjectPane({
    super.key,
    required this.project,
    required this.models,
    required this.activeTab,
    required this.overviewTabId,
    required this.onOpenOverview,
    required this.onOpenModel,
    required this.onImportModel,
    this.onOpenEnvironment,
    this.onOpenProject,
    this.initialCollapsed = const [],
    this.onCollapsedChanged,
    this.workflows,
    this.onOpenWorkflow,
    this.onNewWorkflow,
    this.presets,
    this.onOpenPreset,
    this.onNewPreset,
    this.datasets,
    this.onOpenDataset,
    this.onAddDataset,
    this.evaluations,
    this.onOpenRun,
    this.onNewEvaluation,
    this.training,
    this.onOpenTraining,
    this.onNewTraining,
    this.onOpenNotebook,
    this.onNewNotebook,
    this.menuFor,
  });

  final Project project;
  final ModelsController models;
  final String activeTab;
  final String overviewTabId;
  final VoidCallback onOpenOverview;
  final ValueChanged<Artifact> onOpenModel;
  final VoidCallback? onImportModel;

  /// Opens the Environment editor: the project's Python and its packages.
  final VoidCallback? onOpenEnvironment;

  /// Opens the project editor (its settings).
  final VoidCallback? onOpenProject;

  /// The groups that were folded last time (see [paneGroups]); [onCollapsedChanged] is told of each change.
  final List<String> initialCollapsed;
  final ValueChanged<List<String>>? onCollapsedChanged;

  final WorkflowsController? workflows;
  final ValueChanged<String>? onOpenWorkflow;
  final VoidCallback? onNewWorkflow;
  final PresetsController? presets;
  final ValueChanged<Preset>? onOpenPreset;
  final VoidCallback? onNewPreset;
  final DatasetsController? datasets;
  final ValueChanged<Dataset>? onOpenDataset;
  final VoidCallback? onAddDataset;
  final EvaluationsController? evaluations;
  final ValueChanged<EvaluationRun>? onOpenRun;
  final VoidCallback? onNewEvaluation;
  final TrainingController? training;
  final ValueChanged<TrainingRun>? onOpenTraining;
  final VoidCallback? onNewTraining;
  final ValueChanged<String>? onOpenNotebook;
  final VoidCallback? onNewNotebook;

  /// What the right-click menu of a row offers. No menu when null.
  final List<MenuAction?> Function(ExplorerTarget target)? menuFor;

  @override
  State<ProjectPane> createState() => _ProjectPaneState();
}

class _ProjectPaneState extends State<ProjectPane> {
  final _filterController = TextEditingController();
  late final Set<String> _collapsed = {...widget.initialCollapsed};
  String _filter = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  bool _matches(String text) =>
      _filter.isEmpty || text.toLowerCase().contains(_filter);

  bool _open(String group) => _filter.isNotEmpty || !_collapsed.contains(group);

  void _toggle(String group) {
    setState(() {
      if (!_collapsed.remove(group)) _collapsed.add(group);
    });
    widget.onCollapsedChanged?.call([
      for (final g in paneGroups)
        if (_collapsed.contains(g)) g,
    ]);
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
      AppServices.of(context).envActivity,
    ]),
    builder: (context, _) =>
        _MenuScope(menuFor: widget.menuFor, child: _pane(context)),
  );

  Widget _pane(BuildContext context) {
    final pal = context.pal;
    return Container(
      color: pal.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          _filterBox(context),
          Expanded(
            child: ListView(
              key: const ValueKey('project-pane'),
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                const SizedBox(height: 4),
                ..._top(context),
                ..._now(context),
                ..._data(context),
                ..._modelsGroup(context),
                ..._experiments(context),
                ..._automations(context),
                ..._notebooks(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // The top.

  Widget _header(BuildContext context) {
    final pal = context.pal;
    final open = widget.activeTab == projectEditorTab;
    return Container(
      height: 38,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: pal.panel,
        border: Border(bottom: BorderSide(color: pal.border)),
      ),
      child: HoverBuilder(
        cursor: SystemMouseCursors.click,
        onTap: widget.onOpenProject,
        onSecondaryTapUp: widget.menuFor == null
            ? null
            : (details) => showContextMenu(
                context,
                details.globalPosition,
                widget.menuFor!(const ProjectTarget()),
                title: widget.project.name,
                titleIcon: Icons.folder_rounded,
              ),
        builder: (context, hovered) => Row(
          children: [
            Expanded(
              child: Tooltip(
                message: widget.project.rootPath,
                child: T(
                  widget.project.name,
                  size: 13,
                  weight: FontWeight.w600,
                  color: open ? pal.accent : pal.text,
                  maxLines: 1,
                ),
              ),
            ),
            Icon(
              Icons.tune_rounded,
              size: 15,
              color: hovered || open ? pal.accent : pal.muted,
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }

  Widget _filterBox(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
      child: Container(
        height: 26,
        decoration: BoxDecoration(
          color: pal.field,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: _filter.isNotEmpty
                ? pal.accent.withValues(alpha: 0.5)
                : pal.border,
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
    );
  }

  List<Widget> _top(BuildContext context) {
    final pal = context.pal;
    final services = AppServices.of(context);
    return [
      if (_matches('overview'))
        _Row(
          key: const ValueKey('pane-overview'),
          target: const OverviewTarget(),
          title: 'Overview',
          icon: Icons.dashboard_outlined,
          dense: true,
          active: widget.activeTab == widget.overviewTabId,
          onTap: widget.onOpenOverview,
        ),
      if (widget.onOpenEnvironment != null && _matches('environment'))
        _Row(
          key: const ValueKey('pane-environment'),
          target: const EnvironmentTarget(),
          title: 'Environment',
          icon: Icons.inventory_2_outlined,
          dense: true,
          active: widget.activeTab == '$packagesTabPrefix${widget.project.id}',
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
    ];
  }

  // What is running.

  List<Widget> _now(BuildContext context) {
    final pal = context.pal;
    final id = widget.project.id;
    final items = <Widget>[];
    for (final r in widget.training?.runsOf(id) ?? const <TrainingRun>[]) {
      if (r.status != 'running') continue;
      final progress = widget.training?.live[r.id]?.progress ?? 0;
      items.add(
        _Row(
          key: ValueKey('now-training-${r.id}'),
          title: 'Training ${r.name}',
          icon: Icons.sync_rounded,
          spin: true,
          progress: progress,
          trailing: _Score('${(progress * 100).round()}%'),
          active: widget.activeTab == '$trainingTabPrefix${r.id}',
          onTap: () => widget.onOpenTraining?.call(r),
        ),
      );
    }
    for (final r in widget.evaluations?.runsOf(id) ?? const <EvaluationRun>[]) {
      if (r.status != 'running') continue;
      final progress = widget.evaluations?.progress[r.id] ?? 0;
      items.add(
        _Row(
          key: ValueKey('now-evaluation-${r.id}'),
          title: 'Evaluating ${r.modelName}',
          icon: Icons.sync_rounded,
          spin: true,
          progress: progress,
          trailing: _Score('${(progress * 100).round()}%'),
        ),
      );
    }
    for (final w in widget.workflows?.runningOf(id) ?? const []) {
      items.add(
        _Row(
          key: ValueKey('now-workflow-${w.id}'),
          title: 'Workflow ${w.workflowName}',
          icon: Icons.sync_rounded,
          spin: true,
          active: widget.activeTab == '$workflowTabPrefix${w.workflowName}',
          onTap: () => widget.onOpenWorkflow?.call(w.workflowName),
        ),
      );
    }
    if (items.isEmpty || _filter.isNotEmpty) return const [];
    return [
      Container(
        key: const ValueKey('pane-now'),
        margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        decoration: BoxDecoration(
          color: pal.field,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: pal.border),
        ),
        child: Column(children: items),
      ),
    ];
  }

  // Groups.

  Widget _head(
    BuildContext context, {
    required String group,
    required String label,
    required int count,
    required String addTooltip,
    required List<MenuAction> adds,
    required ExplorerTarget target,
  }) {
    final pal = context.pal;
    final open = _open(group);
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: () => _toggle(group),
      onSecondaryTapUp: widget.menuFor == null
          ? null
          : (details) => showContextMenu(
              context,
              details.globalPosition,
              widget.menuFor!(target),
              title: label,
              titleIcon: Icons.folder_rounded,
            ),
      builder: (context, hovered) => Container(
        key: ValueKey('group-$group'),
        height: 28,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.only(left: 8, right: 6),
        child: Row(
          children: [
            Icon(
              open
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_right_rounded,
              size: 14,
              color: pal.muted,
            ),
            const SizedBox(width: 2),
            T(
              label,
              size: 10.5,
              weight: FontWeight.w700,
              color: pal.muted,
              letterSpacing: 0.6,
            ),
            const SizedBox(width: 6),
            T('$count', size: 10.5, color: pal.muted),
            const Spacer(),
            if (adds.isNotEmpty)
              Builder(
                builder: (button) => Opacity(
                  opacity: hovered ? 1 : 0.35,
                  child: IconBtn(
                    key: ValueKey('add-$group'),
                    icon: Icons.add_rounded,
                    tooltip: addTooltip,
                    size: 22,
                    iconSize: 15,
                    onClick: () => _add(button, label, adds),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The "+" of a group: makes the one thing it makes, or, when it makes more than one kind, asks which.
  void _add(BuildContext button, String label, List<MenuAction> adds) {
    if (adds.length == 1) {
      adds.first.onSelected?.call();
      return;
    }
    final box = button.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(box.size.width, box.size.height));
    showContextMenu(button, at, adds, title: label);
  }

  /// A group: its header and, when open, its rows (or a line that adds the first one).
  List<Widget> _group(
    BuildContext context, {
    required String group,
    required String label,
    required String addTooltip,
    required List<MenuAction> adds,
    required String empty,
    required String none,
    required List<Widget> rows,
    required ExplorerTarget target,
  }) {
    if (_filter.isNotEmpty && rows.isEmpty) return const [];
    return [
      _head(
        context,
        group: group,
        label: label,
        count: rows.length,
        addTooltip: addTooltip,
        adds: adds,
        target: target,
      ),
      if (_open(group))
        if (rows.isEmpty)
          if (adds.isNotEmpty)
            _Row(
              key: ValueKey('empty-$group'),
              title: empty,
              icon: Icons.add_rounded,
              dense: true,
              muted: true,
              onTap: adds.first.onSelected,
            )
          else
            // It cannot be added from here now (no worker, say): the group says it is empty.
            _Row(
              key: ValueKey('none-$group'),
              title: none,
              icon: Icons.remove_rounded,
              dense: true,
              muted: true,
            )
        else
          ...rows,
    ];
  }

  List<Widget> _data(BuildContext context) {
    final pal = context.pal;
    if (widget.datasets == null) return const [];
    final all = [
      ...widget.datasets!.datasetsOf(widget.project.id) ?? const <Dataset>[],
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return _group(
      context,
      group: 'data',
      label: 'DATA',
      addTooltip: 'Add dataset',
      adds: [
        if (widget.onAddDataset != null)
          MenuAction(
            'Add dataset…',
            Icons.dataset_outlined,
            widget.onAddDataset,
          ),
      ],
      empty: 'Add a dataset',
      none: 'No datasets yet',
      target: const GroupTarget('data'),
      rows: [
        for (final d in all)
          if (_matches(d.name))
            _Row(
              key: ValueKey('dataset-${d.id}'),
              target: DatasetTarget(d),
              title: d.name,
              subtitle: _datasetLine(d),
              icon: Icons.table_chart_outlined,
              active: widget.activeTab == 'dataset:${d.id}',
              onTap: () => widget.onOpenDataset?.call(d),
              tooltip: d.path,
              trailing: d.sampleCount == 0 && d.format == 'unknown'
                  ? Icon(Icons.warning_amber_rounded, size: 13, color: pal.warn)
                  : null,
            ),
      ],
    );
  }

  /// `216 samples · 4 classes`, or what is wrong with it.
  static String _datasetLine(Dataset d) {
    if (d.format == 'unknown' && d.sampleCount == 0) {
      return 'Not readable here';
    }
    final parts = [
      '${_count(d.sampleCount)} ${d.sampleCount == 1 ? 'sample' : 'samples'}',
      if (d.classCount > 0)
        '${d.classCount} ${d.classCount == 1 ? 'class' : 'classes'}',
    ];
    return parts.join(' · ');
  }

  List<Widget> _modelsGroup(BuildContext context) {
    final pal = context.pal;
    final all =
        [...widget.models.modelsOf(widget.project.id) ?? const <ModelEntry>[]]
          ..sort(
            (a, b) => a.$1.displayName.toLowerCase().compareTo(
              b.$1.displayName.toLowerCase(),
            ),
          );
    return _group(
      context,
      group: 'models',
      label: 'MODELS',
      addTooltip: 'Import model',
      adds: [
        if (widget.onImportModel != null)
          MenuAction(
            'Import model…',
            Icons.file_open_outlined,
            widget.onImportModel,
          ),
      ],
      empty: 'Import a model',
      none: 'No models yet',
      target: const GroupTarget('models'),
      rows: [
        for (final (artifact, model) in all)
          if (_matches(artifact.displayName)) _modelRow(pal, artifact, model),
      ],
    );
  }

  Widget _modelRow(Pal pal, Artifact artifact, ModelRecord model) {
    final missing = artifact.availabilityStatus == 'missing';
    final weights = artifact.artifactKind == 'weights_only';
    final format = formatName(artifact.format);
    final subtitle = missing
        ? 'File missing'
        : weights
        ? '$format · weights, not runnable yet'
        : [
            format,
            formatBytes(artifact.sizeBytes),
            if (model.nodeCount > 0) '${_count(model.nodeCount)} nodes',
          ].join(' · ');
    return _Row(
      key: ValueKey('model-${artifact.id}'),
      target: ModelTarget(artifact),
      title: _noExtension(artifact.displayName),
      subtitle: subtitle,
      subtitleColor: missing ? pal.err : null,
      icon: missing
          ? Icons.link_off_rounded
          : weights
          ? Icons.data_array_rounded
          : Icons.account_tree_rounded,
      iconColor: missing ? pal.err : null,
      active: widget.activeTab == 'model:${artifact.id}',
      tooltip: artifact.displayName,
      trailing: !missing && model.warnings.isNotEmpty
          ? Tooltip(
              message: model.warnings.join('\n'),
              child: Icon(
                Icons.warning_amber_rounded,
                size: 13,
                color: pal.warn,
              ),
            )
          : null,
      onTap: missing ? null : () => widget.onOpenModel(artifact),
    );
  }

  List<Widget> _experiments(BuildContext context) {
    final pal = context.pal;
    if (widget.training == null && widget.evaluations == null) {
      return const [];
    }
    final id = widget.project.id;
    final entries = <(DateTime, Widget)>[];
    for (final r in widget.training?.runsOf(id) ?? const <TrainingRun>[]) {
      if (!_matches('${r.name} ${r.datasetName}')) continue;
      final running = r.status == 'running';
      entries.add((
        r.createdAt,
        _Row(
          key: ValueKey('training-${r.id}'),
          target: TrainingTarget(r),
          title: r.name,
          subtitle: running
              ? 'Training · running'
              : 'Training · ${_ago(r.createdAt)}',
          icon: _statusIcon(r.status),
          iconColor: _statusColor(pal, r.status),
          subtitleColor: _failed(r.status) ? pal.err : null,
          active: widget.activeTab == '$trainingTabPrefix${r.id}',
          trailing: r.bestValAcc == null
              ? null
              : _Score('${(r.bestValAcc! * 100).toStringAsFixed(1)}%'),
          onTap: () => widget.onOpenTraining?.call(r),
        ),
      ));
    }
    for (final r in widget.evaluations?.runsOf(id) ?? const <EvaluationRun>[]) {
      if (!_matches('${r.modelName} ${r.datasetName}')) continue;
      final done = r.status == 'completed';
      entries.add((
        r.createdAt,
        _Row(
          key: ValueKey('evaluation-${r.id}'),
          target: EvaluationTarget(r),
          title: '${_noExtension(r.modelName)} on ${r.datasetName}',
          subtitle: r.status == 'running'
              ? 'Evaluation · running'
              : 'Evaluation · ${_ago(r.createdAt)}',
          icon: _statusIcon(r.status),
          iconColor: _statusColor(pal, r.status),
          subtitleColor: _failed(r.status) ? pal.err : null,
          active: widget.activeTab == 'run:${r.id}',
          trailing: done
              ? _Score(headline(r).replaceAll(RegExp(r'^\S+ '), ''))
              : null,
          onTap: done ? () => widget.onOpenRun?.call(r) : null,
        ),
      ));
    }
    entries.sort((a, b) => b.$1.compareTo(a.$1));
    return _group(
      context,
      group: 'experiments',
      label: 'EXPERIMENTS',
      addTooltip: 'New training or evaluation',
      adds: [
        if (widget.onNewTraining != null)
          MenuAction(
            'New training run…',
            Icons.model_training_rounded,
            widget.onNewTraining,
          ),
        if (widget.onNewEvaluation != null)
          MenuAction(
            'New evaluation…',
            Icons.bar_chart_rounded,
            widget.onNewEvaluation,
          ),
      ],
      empty: 'Run a training or an evaluation',
      none: 'Nothing has been run yet',
      target: const GroupTarget('experiments'),
      rows: [for (final e in entries) e.$2],
    );
  }

  static bool _failed(String status) =>
      status != 'completed' && status != 'running' && status != 'cancelled';

  static IconData _statusIcon(String status) => switch (status) {
    'completed' => Icons.check_circle_outline_rounded,
    'running' => Icons.sync_rounded,
    'cancelled' => Icons.remove_circle_outline_rounded,
    _ => Icons.error_outline_rounded,
  };

  static Color _statusColor(Pal pal, String status) => switch (status) {
    'completed' => pal.ok,
    'running' => pal.accent,
    'cancelled' => pal.muted,
    _ => pal.err,
  };

  List<Widget> _automations(BuildContext context) {
    final id = widget.project.id;
    final controller = widget.workflows;
    final presets = widget.presets;
    if (controller == null && presets == null) return const [];
    final workflows = [...?controller?.workflowsOf(id)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final saved = [...?presets?.presetsOf(id)]
      ..sort(
        (a, b) => '${a.kind} ${a.name}'.toLowerCase().compareTo(
          '${b.kind} ${b.name}'.toLowerCase(),
        ),
      );
    return _group(
      context,
      group: 'automations',
      label: 'AUTOMATIONS',
      addTooltip: 'New workflow or preset',
      adds: [
        if (widget.onNewWorkflow != null)
          MenuAction(
            'New workflow…',
            Icons.account_tree_outlined,
            widget.onNewWorkflow,
          ),
        if (widget.onNewPreset != null)
          MenuAction('New preset…', Icons.tune_rounded, widget.onNewPreset),
      ],
      empty: 'Make a workflow',
      none: 'No workflows yet',
      target: const GroupTarget('automations'),
      rows: [
        for (final w in workflows)
          if (_matches(w.name))
            _Row(
              key: ValueKey('workflow-${w.name}'),
              target: WorkflowTarget(w.name),
              title: w.name,
              subtitle:
                  'Workflow · ${w.steps.length} ${w.steps.length == 1 ? 'step' : 'steps'}',
              icon: Icons.account_tree_outlined,
              active: widget.activeTab == '$workflowTabPrefix${w.name}',
              onTap: () => widget.onOpenWorkflow?.call(w.name),
            ),
        for (final preset in saved)
          if (_matches('${preset.kind} ${preset.name}'))
            _Row(
              key: ValueKey('preset-${preset.kind}-${preset.name}'),
              target: PresetTarget(preset.kind, preset.name),
              title: preset.name,
              subtitle: 'Preset · ${preset.kind}',
              icon: Icons.tune_rounded,
              active:
                  widget.activeTab ==
                  '$presetTabPrefix${preset.kind}/${preset.name}',
              onTap: () => widget.onOpenPreset?.call(preset),
            ),
      ],
    );
  }

  List<Widget> _notebooks(BuildContext context) {
    if (widget.onOpenNotebook == null) return const [];
    final files = _notebookFiles();
    return _group(
      context,
      group: 'notebooks',
      label: 'NOTEBOOKS',
      addTooltip: 'New notebook',
      adds: [
        if (widget.onNewNotebook != null)
          MenuAction(
            'New notebook',
            Icons.menu_book_outlined,
            widget.onNewNotebook,
          ),
      ],
      empty: 'Make a notebook',
      none: 'No notebooks yet',
      target: const GroupTarget('notebooks'),
      rows: [
        for (final path in files)
          if (_matches(p.basename(path)))
            _Row(
              key: ValueKey('notebook-${p.basename(path)}'),
              target: NotebookTarget(path),
              title: p.basenameWithoutExtension(path),
              subtitle: 'Notebook · edited ${_ago(_modified(path))}',
              icon: Icons.article_outlined,
              active: widget.activeTab == 'notebook:$path',
              onTap: () => widget.onOpenNotebook?.call(path),
            ),
      ],
    );
  }

  /// The notebooks of the project, by name.
  List<String> _notebookFiles() {
    final folder = Directory(p.join(widget.project.rootPath, 'notebooks'));
    if (!folder.existsSync()) return const [];
    try {
      return [
        for (final entity in folder.listSync(followLinks: false))
          if (entity is File && entity.path.toLowerCase().endsWith('.ipynb'))
            entity.path,
      ]..sort(
        (a, b) =>
            p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()),
      );
    } on FileSystemException {
      return const [];
    }
  }

  static DateTime _modified(String path) {
    try {
      return File(path).statSync().modified;
    } on FileSystemException {
      return DateTime.now();
    }
  }

  /// A name without its file extension (`yolov8n.onnx` is `yolov8n`).
  static String _noExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 && name.length - dot <= 12 ? name.substring(0, dot) : name;
  }

  /// 1,234 as `1,234`; larger numbers as `12k`.
  static String _count(int n) => n >= 100000
      ? '${(n / 1000).round()}k'
      : n >= 1000
      ? n.toString().replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'),
          (m) => '${m[1]},',
        )
      : '$n';

  /// How long ago, in words a person says: `just now`, `5 min ago`, `3 h ago`, `yesterday`, `4 days ago`.
  static String _ago(DateTime time) {
    final d = DateTime.now().toUtc().difference(time.toUtc());
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    if (d.inDays == 1) return 'yesterday';
    if (d.inDays < 30) return '${d.inDays} days ago';
    return '${d.inDays ~/ 30} mo ago';
  }
}

/// A figure at the right of a row (a score, a percentage).
class _Score extends StatelessWidget {
  const _Score(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      MonoText(text, size: 10.5, color: context.pal.muted);
}

/// One row of the pane: an icon, a name and, under it, a line that says what it is.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.subtitleColor,
    this.iconColor,
    this.trailing,
    this.active = false,
    this.muted = false,
    this.dense = false,
    this.spin = false,
    this.progress,
    this.tooltip,
    this.onTap,
    this.target,
  });

  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final IconData icon;
  final Color? iconColor;
  final Widget? trailing;
  final bool active;
  final bool muted;

  /// One line high (the rows at the top and the "add the first" lines).
  final bool dense;

  /// The icon turns: something is going on.
  final bool spin;

  /// A bar under the name, from 0 to 1.
  final double? progress;
  final String? tooltip;
  final VoidCallback? onTap;

  /// What a right click on this row is about; none, no menu.
  final ExplorerTarget? target;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final menuFor = _MenuScope.of(context);
    final target = this.target;
    final twoLines = !dense && (subtitle != null || progress != null);
    Widget row = HoverBuilder(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: onTap,
      onSecondaryTapUp: target == null || menuFor == null
          ? null
          : (details) => showContextMenu(
              context,
              details.globalPosition,
              menuFor(target),
              title: title,
              titleIcon: icon,
            ),
      builder: (context, hovered) {
        final bg = active
            ? pal.accent.withValues(alpha: pal.dark ? 0.22 : 0.13)
            : hovered && onTap != null
            ? pal.hover.withValues(alpha: 0.7)
            : Colors.transparent;
        final glyph = Icon(
          icon,
          size: 15,
          color: iconColor ?? (active ? pal.accent : pal.muted),
        );
        return Container(
          constraints: BoxConstraints(minHeight: twoLines ? 40 : 28),
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: active ? pal.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox(width: 20, child: spin ? _Spin(child: glyph) : glyph),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    T(
                      title,
                      size: 12.5,
                      weight: active ? FontWeight.w600 : FontWeight.w500,
                      color: muted ? pal.muted : pal.text,
                      maxLines: 1,
                    ),
                    if (progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0.0, 1.0),
                            minHeight: 3,
                            color: pal.accent,
                            backgroundColor: pal.border,
                          ),
                        ),
                      )
                    else if (subtitle != null && !dense)
                      T(
                        subtitle!,
                        size: 11,
                        color: subtitleColor ?? pal.muted,
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        );
      },
    );
    if (tooltip != null) row = Tooltip(message: tooltip!, child: row);
    return row;
  }
}

class _Spin extends StatefulWidget {
  const _Spin({required this.child});

  final Widget child;

  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _controller, child: widget.child);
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
