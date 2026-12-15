import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../core/log.dart';
import '../../theme/theme.dart';
import '../models/models_controller.dart';
import '../tasks/tasks_controller.dart';

enum _WarningScope { project, current, runtime }

/// Issue item rendered inside a collapsible group in [WarningsPane].
class WarningEntry {
  const WarningEntry({
    required this.message,
    required this.isError,
    this.sourceTag,
    this.artifact,
    this.opensSettings = false,
  });

  final String message;
  final bool isError;
  final String? sourceTag;
  final Artifact? artifact;
  final bool opensSettings;

  String get searchable => '$message ${sourceTag ?? ''}'.toLowerCase();
}

/// Group of warnings belonging to one model artifact or the runtime environment.
class WarningGroup {
  const WarningGroup({
    required this.keyId,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.items,
    this.isRuntime = false,
    this.isCurrentModel = false,
  });

  final String keyId;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<WarningEntry> items;
  final bool isRuntime;
  final bool isCurrentModel;

  int get errorCount => items.where((i) => i.isError).length;
  int get warningCount => items.where((i) => !i.isError).length;
}

/// Aggregated warnings snapshot for the active project and worker runtime.
class ProjectWarningsSnapshot {
  const ProjectWarningsSnapshot({
    required this.groups,
    required this.totalCount,
    required this.errorCount,
    required this.warningCount,
    required this.currentCount,
    required this.runtimeCount,
  });

  final List<WarningGroup> groups;
  final int totalCount;
  final int errorCount;
  final int warningCount;
  final int currentCount;
  final int runtimeCount;

  /// Collects model, missing-artifact, worker, and log warnings for [project].
  static ProjectWarningsSnapshot collect({
    required Project project,
    required ModelsController models,
    required TasksController tasks,
    required LogStore log,
    String? activeArtifactId,
  }) {
    final groups = <WarningGroup>[];
    final entries = models.modelsOf(project.id) ?? const <ModelEntry>[];

    for (final (artifact, model) in entries) {
      final items = <WarningEntry>[];
      if (artifact.availabilityStatus == 'missing') {
        items.add(
          WarningEntry(
            message: 'Model file missing at ${artifact.uri}',
            isError: true,
            sourceTag: 'artifact',
            artifact: artifact,
          ),
        );
      }
      final liveIr = models.viewer(artifact.id)?.ir;
      final warningList = liveIr?.warnings ?? model.warnings;
      for (final msg in warningList) {
        items.add(
          WarningEntry(
            message: msg,
            isError: false,
            sourceTag: artifact.format,
            artifact: artifact,
          ),
        );
      }
      if (items.isNotEmpty) {
        groups.add(
          WarningGroup(
            keyId: 'model:${artifact.id}',
            title: artifact.displayName,
            subtitle:
                '${model.nodeCount} nodes · ${model.supportLevel} support',
            icon: Icons.account_tree_rounded,
            items: items,
            isCurrentModel: artifact.id == activeArtifactId,
          ),
        );
      }
    }

    final runtimeItems = <WarningEntry>[];
    final workerError = tasks.worker.error;
    if (workerError != null) {
      runtimeItems.add(
        WarningEntry(
          message: '${workerError.message} (${workerError.diagnosticId})',
          isError: tasks.worker.state == WorkerState.failed,
          sourceTag: 'worker',
          opensSettings: true,
        ),
      );
    }

    for (final raw in log.lines.toList().reversed) {
      final parsed = ParsedLogLine.parse(raw);
      if (parsed.level == LogSeverity.info) continue;
      runtimeItems.add(
        WarningEntry(
          message: parsed.message,
          isError: parsed.level == LogSeverity.error,
          sourceTag: '${parsed.source} · ${parsed.timeText}',
          opensSettings: parsed.source == 'worker',
        ),
      );
    }

    if (runtimeItems.isNotEmpty) {
      groups.add(
        WarningGroup(
          keyId: 'runtime',
          title: 'Runtime & Logs',
          subtitle: 'Worker ${tasks.worker.state.name}',
          icon: Icons.memory_rounded,
          items: runtimeItems,
          isRuntime: true,
        ),
      );
    }

    var errorCount = 0;
    var warningCount = 0;
    var currentCount = 0;
    for (final group in groups) {
      errorCount += group.errorCount;
      warningCount += group.warningCount;
      if (group.isCurrentModel) currentCount += group.items.length;
    }

    return ProjectWarningsSnapshot(
      groups: groups,
      totalCount: errorCount + warningCount,
      errorCount: errorCount,
      warningCount: warningCount,
      currentCount: currentCount,
      runtimeCount: runtimeItems.length,
    );
  }
}

/// Android Studio-style hierarchical Warnings & Problems pane.
class WarningsPane extends StatefulWidget {
  const WarningsPane({
    super.key,
    required this.snapshot,
    required this.activeModelName,
    required this.onOpenModel,
    required this.onOpenSettings,
    this.onClose,
  });

  final ProjectWarningsSnapshot snapshot;
  final String? activeModelName;
  final ValueChanged<Artifact> onOpenModel;
  final VoidCallback onOpenSettings;
  final VoidCallback? onClose;

  @override
  State<WarningsPane> createState() => _WarningsPaneState();
}

class _WarningsPaneState extends State<WarningsPane> {
  final _search = TextEditingController();
  final Set<String> _collapsed = {};

  _WarningScope _scope = _WarningScope.project;
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<WarningGroup> _scopedGroups() {
    final base = [
      for (final group in widget.snapshot.groups)
        if (_matchesScope(group)) group,
    ];
    if (_query.isEmpty) return base;
    return [
      for (final group in base)
        if (_filterGroup(group) case final filtered
            when filtered.items.isNotEmpty)
          filtered,
    ];
  }

  bool _matchesScope(WarningGroup group) => switch (_scope) {
    _WarningScope.project => true,
    _WarningScope.current => group.isCurrentModel,
    _WarningScope.runtime => group.isRuntime,
  };

  WarningGroup _filterGroup(WarningGroup group) {
    if (group.title.toLowerCase().contains(_query)) return group;
    return WarningGroup(
      keyId: group.keyId,
      title: group.title,
      subtitle: group.subtitle,
      icon: group.icon,
      isRuntime: group.isRuntime,
      isCurrentModel: group.isCurrentModel,
      items: [
        for (final item in group.items)
          if (item.searchable.contains(_query)) item,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final snap = widget.snapshot;
    final groups = _scopedGroups();
    final allCollapsed =
        groups.isNotEmpty && groups.every((g) => _collapsed.contains(g.keyId));

    return Container(
      color: p.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DrawBottomBorder(
            color: p.border,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: snap.totalCount > 0 ? p.warn : p.muted,
                  ),
                  const SizedBox(width: 7),
                  const Expanded(
                    child: T(
                      'Warnings',
                      size: 12.5,
                      weight: FontWeight.w600,
                      maxLines: 1,
                    ),
                  ),
                  if (snap.totalCount > 0) ...[
                    CountBadge(count: snap.totalCount),
                    const SizedBox(width: 4),
                  ],
                  if (groups.isNotEmpty)
                    IconBtn(
                      tooltip: allCollapsed ? 'Expand all' : 'Collapse all',
                      icon: allCollapsed
                          ? Icons.unfold_more_rounded
                          : Icons.unfold_less_rounded,
                      size: 24,
                      iconSize: 14,
                      onClick: () => setState(() {
                        if (allCollapsed) {
                          _collapsed.clear();
                        } else {
                          _collapsed.addAll(groups.map((g) => g.keyId));
                        }
                      }),
                    ),
                  if (widget.onClose != null) ...[
                    const SizedBox(width: 2),
                    IconBtn(
                      tooltip: 'Close warnings pane',
                      icon: Icons.close_rounded,
                      size: 24,
                      iconSize: 14,
                      onClick: widget.onClose,
                    ),
                  ],
                ],
              ),
            ),
          ),
          DrawBottomBorder(
            color: p.border,
            child: Container(
              height: 32,
              color: p.sidebar,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _ScopeTab(
                    label: 'Project',
                    count: snap.totalCount,
                    selected: _scope == _WarningScope.project,
                    onTap: () => setState(() => _scope = _WarningScope.project),
                  ),
                  _ScopeTab(
                    label: 'Current',
                    count: snap.currentCount,
                    selected: _scope == _WarningScope.current,
                    onTap: () => setState(() => _scope = _WarningScope.current),
                  ),
                  _ScopeTab(
                    label: 'Runtime',
                    count: snap.runtimeCount,
                    selected: _scope == _WarningScope.runtime,
                    onTap: () => setState(() => _scope = _WarningScope.runtime),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            child: Container(
              height: 26,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: _query.isNotEmpty
                      ? p.accent.withValues(alpha: 0.5)
                      : p.border,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Icon(Icons.search_rounded, size: 12.5, color: p.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      style: TextStyle(fontSize: 11.5, color: p.text),
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Filter warnings…',
                        hintStyle: TextStyle(fontSize: 11.5, color: p.muted),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (_query.isNotEmpty)
                    IconBtn(
                      tooltip: 'Clear filter',
                      icon: Icons.close_rounded,
                      size: 20,
                      iconSize: 11,
                      onClick: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? _emptyState(context)
                : ListView(
                    padding: const EdgeInsets.only(bottom: 8),
                    children: [
                      for (final group in groups)
                        _GroupSection(
                          group: group,
                          expanded: !_collapsed.contains(group.keyId),
                          onToggle: () => setState(() {
                            if (!_collapsed.remove(group.keyId)) {
                              _collapsed.add(group.keyId);
                            }
                          }),
                          onTapItem: (item) {
                            if (item.artifact case final artifact?) {
                              widget.onOpenModel(artifact);
                            } else if (item.opensSettings) {
                              widget.onOpenSettings();
                            }
                          },
                        ),
                    ],
                  ),
          ),
          DrawTopBorder(
            color: p.border,
            child: Container(
              height: 26,
              color: p.sidebar,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 12, color: p.err),
                  const SizedBox(width: 4),
                  T('${snap.errorCount}', size: 11, color: p.muted),
                  const SizedBox(width: 10),
                  Icon(Icons.warning_amber_rounded, size: 12, color: p.warn),
                  const SizedBox(width: 4),
                  T('${snap.warningCount}', size: 11, color: p.muted),
                  const Spacer(),
                  T(
                    snap.totalCount == 0
                        ? 'No issues'
                        : '${snap.totalCount} total',
                    size: 11,
                    color: p.muted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final p = context.pal;
    final hasFilter = _query.isNotEmpty;
    final msg = hasFilter
        ? 'No warnings match "$_query".'
        : switch (_scope) {
            _WarningScope.current =>
              widget.activeModelName == null
                  ? 'Open a model tab to inspect its warnings.'
                  : 'No warnings in ${widget.activeModelName}.',
            _WarningScope.runtime => 'No worker or runtime warnings logged.',
            _WarningScope.project =>
              'No model IR, missing file, or runtime warnings.',
          };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border, width: 1),
              ),
              child: Icon(
                hasFilter
                    ? Icons.search_off_rounded
                    : Icons.check_circle_outline_rounded,
                size: 17,
                color: hasFilter ? p.muted : p.ok,
              ),
            ),
            const SizedBox(height: 10),
            T(
              hasFilter ? 'No matching warnings' : 'No warnings',
              size: 12.5,
              weight: FontWeight.w600,
              color: p.text,
            ),
            const SizedBox(height: 4),
            T(
              msg,
              size: 11.5,
              color: p.muted,
              align: TextAlign.center,
              maxLines: 3,
            ),
            if (hasFilter) ...[
              const SizedBox(height: 10),
              Btn(
                label: 'Clear filter',
                height: 24,
                outlined: true,
                fontSize: 11,
                onClick: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScopeTab extends StatelessWidget {
  const _ScopeTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? p.panel
              : (hovered ? p.hover.withValues(alpha: 0.7) : Colors.transparent),
          border: Border(
            right: BorderSide(color: p.border, width: 1),
            bottom: BorderSide(
              color: selected ? p.accent : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            T(
              label,
              size: 11.5,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? p.text : p.muted,
            ),
            if (count > 0) ...[
              const SizedBox(width: 5),
              CountBadge(count: count, active: selected),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupSection extends StatelessWidget {
  const _GroupSection({
    required this.group,
    required this.expanded,
    required this.onToggle,
    required this.onTapItem,
  });

  final WarningGroup group;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<WarningEntry> onTapItem;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoverBuilder(
          cursor: SystemMouseCursors.click,
          onTap: onToggle,
          builder: (context, hovered) => Container(
            color: hovered ? p.hover : p.sidebar.withValues(alpha: 0.6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Icon(
                  expanded
                      ? Icons.expand_more_rounded
                      : Icons.chevron_right_rounded,
                  size: 15,
                  color: p.muted,
                ),
                const SizedBox(width: 4),
                Icon(group.icon, size: 13.5, color: p.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T(
                        group.title,
                        size: 12,
                        weight: FontWeight.w600,
                        color: p.text,
                        maxLines: 1,
                      ),
                      T(
                        group.subtitle,
                        size: 10.5,
                        color: p.muted,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                CountBadge(count: group.items.length),
              ],
            ),
          ),
        ),
        if (expanded)
          for (final item in group.items)
            _WarningItemRow(item: item, onTap: () => onTapItem(item)),
      ],
    );
  }
}

class _WarningItemRow extends StatelessWidget {
  const _WarningItemRow({required this.item, required this.onTap});

  final WarningEntry item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = item.isError ? p.err : p.warn;
    final clickable = item.artifact != null || item.opensSettings;

    return HoverBuilder(
      cursor: clickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onTap: clickable ? onTap : null,
      builder: (context, hovered) => Container(
        decoration: BoxDecoration(
          color: hovered ? p.hover.withValues(alpha: 0.7) : p.field,
          border: Border(bottom: BorderSide(color: p.border, width: 1)),
        ),
        padding: const EdgeInsets.fromLTRB(26, 7, 10, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Icon(
                item.isError
                    ? Icons.error_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 13.5,
                color: color,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(item.message, size: 11.5, color: p.text, maxLines: 3),
                  if (item.sourceTag case final tag? when tag.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    MonoText(
                      item.opensSettings ? '$tag · Open Settings' : tag,
                      size: 10.5,
                      color: item.opensSettings ? p.accent : p.muted,
                      maxLines: 1,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
