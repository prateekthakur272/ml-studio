import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../core/log.dart';
import '../../theme/theme.dart';
import 'tasks_controller.dart';

enum _TaskFilter { all, active, failed }

enum _LogLevelFilter { all, info, warning, error }

/// Bottom IDE pane for background tasks and structured application logs.
class TaskPanel extends StatefulWidget {
  const TaskPanel({
    super.key,
    required this.controller,
    required this.log,
    required this.activeProjectId,
    this.onClose,
  });

  final TasksController controller;
  final LogStore log;
  final String? activeProjectId;
  final VoidCallback? onClose;

  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  final _logSearch = TextEditingController();

  int _tabIndex = 0;
  _TaskFilter _taskFilter = _TaskFilter.all;
  _LogLevelFilter _logFilter = _LogLevelFilter.all;
  String _logQuery = '';
  bool _copiedLogs = false;

  @override
  void dispose() {
    _logSearch.dispose();
    super.dispose();
  }

  void _copyFilteredLogs(List<ParsedLogLine> entries) {
    if (entries.isEmpty) return;
    final text = entries.map((e) => e.plainLine).join('\n');
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _copiedLogs = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedLogs = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final tasks = widget.controller.tasks;
    final runningCount = tasks.where((t) => !t.status.isTerminal).length;

    return Container(
      color: p.panel,
      child: Column(
        children: [
          _header(context, tasks.length, runningCount),
          Expanded(
            child: Container(
              color: p.bg,
              child: _tabIndex == 0 ? _tasksView(context) : _logsView(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, int taskCount, int runningCount) {
    final p = context.pal;
    final ready = widget.controller.worker.state == WorkerState.ready;

    return DrawBottomBorder(
      color: p.border,
      child: Container(
        height: 36,
        color: p.panel,
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PaneTab(
                              label: 'Tasks',
                              icon: Icons.checklist_rounded,
                              count: taskCount,
                              badgeColor: runningCount > 0 ? p.accent : null,
                              active: _tabIndex == 0,
                              onTap: () => setState(() => _tabIndex = 0),
                            ),
                            ListenableBuilder(
                              listenable: widget.log,
                              builder: (context, _) => _PaneTab(
                                label: 'Logs',
                                icon: Icons.terminal_rounded,
                                count: widget.log.lines.length,
                                active: _tabIndex == 1,
                                onTap: () => setState(() => _tabIndex = 1),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 10, right: 6),
                          child: _tabIndex == 0
                              ? _taskControls(context, ready)
                              : _logControls(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onClose != null) ...[
              Container(width: 1, height: 18, color: p.border),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: IconBtn(
                  tooltip: 'Close task pane',
                  icon: Icons.close_rounded,
                  size: 24,
                  iconSize: 14,
                  onClick: widget.onClose,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _taskControls(BuildContext context, bool ready) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FilterChip(
          label: 'All',
          active: _taskFilter == _TaskFilter.all,
          onTap: () => setState(() => _taskFilter = _TaskFilter.all),
        ),
        const SizedBox(width: 4),
        _FilterChip(
          label: 'Active',
          active: _taskFilter == _TaskFilter.active,
          onTap: () => setState(() => _taskFilter = _TaskFilter.active),
        ),
        const SizedBox(width: 4),
        _FilterChip(
          label: 'Failed',
          active: _taskFilter == _TaskFilter.failed,
          onTap: () => setState(() => _taskFilter = _TaskFilter.failed),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: ready
              ? 'Checks that the worker runs and cancels tasks'
              : 'The Python worker is not ready',
          child: Btn(
            label: 'Run worker self-test',
            icon: Icons.play_arrow_rounded,
            height: 24,
            outlined: true,
            fontSize: 11.5,
            onClick: ready
                ? () => widget.controller.runSelfTest(
                    projectId: widget.activeProjectId,
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Widget _logControls(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: widget.log,
      builder: (context, _) {
        final entries = _filteredLogs();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FilterChip(
              label: 'All',
              active: _logFilter == _LogLevelFilter.all,
              onTap: () => setState(() => _logFilter = _LogLevelFilter.all),
            ),
            const SizedBox(width: 4),
            _FilterChip(
              label: 'Info',
              dotColor: p.accent,
              active: _logFilter == _LogLevelFilter.info,
              onTap: () => setState(() => _logFilter = _LogLevelFilter.info),
            ),
            const SizedBox(width: 4),
            _FilterChip(
              label: 'Warn',
              dotColor: p.warn,
              active: _logFilter == _LogLevelFilter.warning,
              onTap: () => setState(() => _logFilter = _LogLevelFilter.warning),
            ),
            const SizedBox(width: 4),
            _FilterChip(
              label: 'Err',
              dotColor: p.err,
              active: _logFilter == _LogLevelFilter.error,
              onTap: () => setState(() => _logFilter = _LogLevelFilter.error),
            ),
            const SizedBox(width: 8),
            Container(
              width: 145,
              height: 24,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: _logQuery.isNotEmpty
                      ? p.accent.withValues(alpha: 0.5)
                      : p.border,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Icon(Icons.search_rounded, size: 12, color: p.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _logSearch,
                      style: TextStyle(fontSize: 11, color: p.text),
                      onChanged: (v) =>
                          setState(() => _logQuery = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Filter logs…',
                        hintStyle: TextStyle(fontSize: 11, color: p.muted),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (_logQuery.isNotEmpty)
                    IconBtn(
                      tooltip: 'Clear search',
                      icon: Icons.close_rounded,
                      size: 20,
                      iconSize: 11,
                      onClick: () {
                        _logSearch.clear();
                        setState(() => _logQuery = '');
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            IconBtn(
              tooltip: _copiedLogs ? 'Copied logs' : 'Copy logs',
              icon: _copiedLogs ? Icons.check_rounded : Icons.copy_all_rounded,
              size: 24,
              iconSize: 13.5,
              color: _copiedLogs ? p.ok : null,
              onClick: entries.isNotEmpty
                  ? () => _copyFilteredLogs(entries)
                  : null,
            ),
            const SizedBox(width: 2),
            IconBtn(
              tooltip: 'Clear logs',
              icon: Icons.delete_sweep_outlined,
              size: 24,
              iconSize: 14,
              onClick: widget.log.lines.isNotEmpty ? widget.log.clear : null,
            ),
          ],
        );
      },
    );
  }

  Widget _tasksView(BuildContext context) {
    final p = context.pal;
    final ready = widget.controller.worker.state == WorkerState.ready;
    final all = widget.controller.tasks;
    final tasks = [
      for (final task in all)
        if (_matchesTaskFilter(task)) task,
    ];

    if (tasks.isEmpty) {
      final filtered = _taskFilter != _TaskFilter.all && all.isNotEmpty;
      return _EmptyPaneState(
        icon: Icons.checklist_rounded,
        illustration: filtered
            ? IllustrationKind.noResults
            : IllustrationKind.tasks,
        title: filtered
            ? 'No ${_taskFilter.name} tasks'
            : 'No background tasks',
        subtitle: filtered ? 'No tasks match the current filter.' : 'Model imports, worker diagnostics, and inspection jobs appear here.',
        actionLabel: filtered
            ? 'Show all tasks'
            : (ready ? 'Run worker self-test' : null),
        onAction: filtered
            ? () => setState(() => _taskFilter = _TaskFilter.all)
            : (ready
                  ? () => widget.controller.runSelfTest(
                      projectId: widget.activeProjectId,
                    )
                  : null),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560;
        return Column(
          children: [
            if (wide)
              DrawBottomBorder(
                color: p.border,
                child: Container(
                  height: 25,
                  color: p.sidebar,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: const Row(
                    children: [
                      SizedBox(
                        width: 108,
                        child: T('STATUS', size: 10, weight: FontWeight.w600),
                      ),
                      Expanded(
                        child: T('TASK', size: 10, weight: FontWeight.w600),
                      ),
                      SizedBox(
                        width: 140,
                        child: T('PROGRESS', size: 10, weight: FontWeight.w600),
                      ),
                      SizedBox(
                        width: 82,
                        child: T('UPDATED', size: 10, weight: FontWeight.w600),
                      ),
                      SizedBox(width: 72),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: ListView.separated(
                itemCount: tasks.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, thickness: 1, color: p.border),
                itemBuilder: (context, index) => _TaskRow(
                  task: tasks[index],
                  wide: wide,
                  statusColor: _taskColor(p, tasks[index].status),
                  onCancel: tasks[index].status == TaskStatus.running
                      ? () => widget.controller.cancel(tasks[index].id)
                      : null,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  bool _matchesTaskFilter(TaskRecord task) => switch (_taskFilter) {
    _TaskFilter.all => true,
    _TaskFilter.active => !task.status.isTerminal,
    _TaskFilter.failed =>
      task.status == TaskStatus.failed ||
          task.status == TaskStatus.rejected ||
          task.status == TaskStatus.interrupted,
  };

  Color _taskColor(Pal p, TaskStatus status) => switch (status) {
    TaskStatus.completed => p.ok,
    TaskStatus.failed || TaskStatus.rejected || TaskStatus.interrupted => p.err,
    TaskStatus.cancelled || TaskStatus.cancelling => p.warn,
    TaskStatus.created ||
    TaskStatus.queued ||
    TaskStatus.starting ||
    TaskStatus.running => p.accent,
  };

  List<ParsedLogLine> _filteredLogs() {
    final parsed = [
      for (final raw in widget.log.lines.toList().reversed)
        ParsedLogLine.parse(raw),
    ];
    return [
      for (final entry in parsed)
        if (_matchesLog(entry)) entry,
    ];
  }

  bool _matchesLog(ParsedLogLine entry) {
    final levelMatch = switch (_logFilter) {
      _LogLevelFilter.all => true,
      _LogLevelFilter.info => entry.level == LogSeverity.info,
      _LogLevelFilter.warning => entry.level == LogSeverity.warning,
      _LogLevelFilter.error => entry.level == LogSeverity.error,
    };
    if (!levelMatch) return false;
    if (_logQuery.isEmpty) return true;
    return entry.searchable.contains(_logQuery);
  }

  Widget _logsView(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: widget.log,
      builder: (context, _) {
        final entries = _filteredLogs();
        if (entries.isEmpty) {
          final hasAny = widget.log.lines.isNotEmpty;
          return _EmptyPaneState(
            icon: Icons.terminal_rounded,
            illustration: hasAny
                ? IllustrationKind.noResults
                : IllustrationKind.console,
            title: hasAny ? 'No matching log entries' : 'Console is empty',
            subtitle: hasAny
                ? 'Try clearing the level filter or search query.'
                : 'Application events, task transitions, and worker output appear here.',
            actionLabel: hasAny ? 'Reset filters' : null,
            onAction: hasAny
                ? () {
                    _logSearch.clear();
                    setState(() {
                      _logFilter = _LogLevelFilter.all;
                      _logQuery = '';
                    });
                  }
                : null,
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 560;
            return Column(
              children: [
                if (wide)
                  DrawBottomBorder(
                    color: p.border,
                    child: Container(
                      height: 25,
                      color: p.sidebar,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: const Row(
                        children: [
                          SizedBox(
                            width: 72,
                            child: T('TIME', size: 10, weight: FontWeight.w600),
                          ),
                          SizedBox(
                            width: 60,
                            child: T(
                              'LEVEL',
                              size: 10,
                              weight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(
                            width: 82,
                            child: T(
                              'SOURCE',
                              size: 10,
                              weight: FontWeight.w600,
                            ),
                          ),
                          Expanded(
                            child: T(
                              'MESSAGE',
                              size: 10,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, thickness: 1, color: p.border),
                    itemBuilder: (context, index) =>
                        _LogRow(entry: entries[index], wide: wide),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PaneTab extends StatelessWidget {
  const _PaneTab({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.count,
    this.badgeColor,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final int? count;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) {
        final bg = active
            ? p.bg
            : (hovered ? p.hover.withValues(alpha: 0.7) : Colors.transparent);
        return Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              right: BorderSide(color: p.border, width: 1),
              bottom: BorderSide(
                color: active ? p.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: active ? p.accent : p.muted),
              const SizedBox(width: 7),
              T(
                label,
                size: 12,
                weight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? p.text : p.muted,
              ),
              if (count != null && count! > 0) ...[
                const SizedBox(width: 7),
                if (badgeColor != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor!.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: badgeColor!.withValues(alpha: 0.35),
                      ),
                    ),
                    child: T(
                      '$count',
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: badgeColor,
                    ),
                  )
                else
                  CountBadge(count: count!, active: active),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: active
              ? p.accent.withValues(alpha: 0.14)
              : (hovered ? p.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: active ? p.accent.withValues(alpha: 0.45) : p.border,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
            ],
            T(
              label,
              size: 11,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? p.accent : p.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPaneState extends StatelessWidget {
  const _EmptyPaneState({
    required this.icon,
    required this.illustration,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final IllustrationKind illustration;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Illustration(illustration, size: 56),
            const SizedBox(height: 6),
            T(title, size: 12.5, weight: FontWeight.w600, color: p.text),
            const SizedBox(height: 3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: T(
                subtitle,
                size: 11.5,
                color: p.muted,
                align: TextAlign.center,
                maxLines: 2,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 10),
              Btn(
                label: actionLabel!,
                height: 26,
                outlined: true,
                fontSize: 11.5,
                onClick: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.wide,
    required this.statusColor,
    required this.onCancel,
  });

  final TaskRecord task;
  final bool wide;
  final Color statusColor;
  final VoidCallback? onCancel;

  String _displayName(String type) => switch (type) {
    selfTestType => 'Worker self-test',
    _ => type,
  };

  String _formatTime(DateTime utc) {
    final local = utc.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  String _formatDuration(Duration d) {
    if (d.inMilliseconds < 1000) return '${d.inMilliseconds}ms';
    if (d.inSeconds < 60) {
      return '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
    }
    return '${d.inMinutes}m ${d.inSeconds % 60}s';
  }

  String? _parseErrorSummary(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final code = decoded['code'] as String?;
        final message = decoded['message'] as String?;
        if (code != null && message != null) return '$code: $message';
        return message ?? code ?? raw;
      }
    } catch (_) {}
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shortId = task.id.length > 8 ? task.id.substring(0, 8) : task.id;
    final duration = _formatDuration(task.updatedAt.difference(task.createdAt));
    final errorSummary = _parseErrorSummary(task.errorJson);
    final pct = (task.progress.clamp(0.0, 1.0) * 100).round();

    return HoverBuilder(
      builder: (context, hovered) => Container(
        color: hovered ? p.hover.withValues(alpha: 0.4) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                children: [
                  SizedBox(
                    width: 108,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: StatusPill(
                        label: task.status.name,
                        color: statusColor,
                        dot: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: T(
                            _displayName(task.taskType),
                            size: 12.5,
                            weight: FontWeight.w500,
                            color: p.text,
                            maxLines: 1,
                          ),
                        ),
                        const SizedBox(width: 8),
                        MonoText(shortId, size: 10.5, color: p.muted),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: task.status.isTerminal
                        ? MonoText(
                            duration,
                            size: 11,
                            color: p.muted,
                            maxLines: 1,
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: task.progress > 0
                                        ? task.progress
                                        : null,
                                    minHeight: 4,
                                    backgroundColor: p.border,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 32,
                                child: MonoText(
                                  '$pct%',
                                  size: 10.5,
                                  color: p.muted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  SizedBox(
                    width: 82,
                    child: MonoText(
                      _formatTime(task.updatedAt),
                      size: 11,
                      color: p.muted,
                    ),
                  ),
                  SizedBox(
                    width: 72,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: onCancel != null
                          ? Btn(
                              label: 'Cancel',
                              height: 24,
                              outlined: true,
                              danger: true,
                              fontSize: 11,
                              onClick: onCancel,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              )
            else ...[
              Row(
                children: [
                  StatusPill(
                    label: task.status.name,
                    color: statusColor,
                    dot: true,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: T(
                      _displayName(task.taskType),
                      size: 12,
                      weight: FontWeight.w500,
                      color: p.text,
                      maxLines: 1,
                    ),
                  ),
                  if (onCancel != null) ...[
                    const SizedBox(width: 8),
                    Btn(
                      label: 'Cancel',
                      height: 22,
                      outlined: true,
                      danger: true,
                      fontSize: 11,
                      onClick: onCancel,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              if (task.status.isTerminal)
                MonoText(
                  '${_formatTime(task.updatedAt)} · $duration · #$shortId',
                  size: 10.5,
                  color: p.muted,
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: task.progress > 0 ? task.progress : null,
                    minHeight: 4,
                    backgroundColor: p.border,
                    color: p.accent,
                  ),
                ),
            ],
            if (errorSummary != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: p.err.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(4),
                  border: Border(left: BorderSide(color: p.err, width: 2)),
                ),
                child: MonoText(
                  errorSummary,
                  size: 11,
                  color: p.err,
                  maxLines: 2,
                  softWrap: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.wide});

  final ParsedLogLine entry;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (levelLabel, levelColor) = switch (entry.level) {
      LogSeverity.info => ('INFO', p.accent),
      LogSeverity.warning => ('WARN', p.warn),
      LogSeverity.error => ('ERR', p.err),
    };
    final hasStripe = entry.level != LogSeverity.info;

    Widget levelBadge() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: levelColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: T(
        levelLabel,
        size: 10,
        weight: FontWeight.w700,
        color: levelColor,
      ),
    );

    Widget messageBlock() => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (entry.code case final code? when code.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: p.panel,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: p.border, width: 1),
            ),
            child: MonoText(code, size: 10, color: p.muted),
          ),
        ],
        Expanded(
          child: MonoText(
            entry.message,
            size: 11.5,
            color: entry.level == LogSeverity.error ? p.err : p.text,
            maxLines: 3,
            softWrap: true,
          ),
        ),
      ],
    );

    return HoverBuilder(
      builder: (context, hovered) => Container(
        decoration: BoxDecoration(
          color: hovered
              ? p.hover.withValues(alpha: 0.45)
              : (entry.level == LogSeverity.error
                    ? p.err.withValues(alpha: 0.04)
                    : Colors.transparent),
          border: hasStripe
              ? Border(left: BorderSide(color: levelColor, width: 2))
              : null,
        ),
        padding: EdgeInsets.fromLTRB(hasStripe ? 10 : 12, 6, 8, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 72,
                          child: MonoText(
                            entry.timeText,
                            size: 11,
                            color: p.muted,
                          ),
                        ),
                        SizedBox(
                          width: 60,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: levelBadge(),
                          ),
                        ),
                        SizedBox(
                          width: 82,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: MonoText(
                              entry.source,
                              size: 11,
                              color: p.muted,
                              maxLines: 1,
                            ),
                          ),
                        ),
                        Expanded(child: messageBlock()),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            MonoText(
                              entry.timeText,
                              size: 10.5,
                              color: p.muted,
                            ),
                            const SizedBox(width: 6),
                            levelBadge(),
                            const SizedBox(width: 6),
                            Flexible(
                              child: MonoText(
                                entry.source,
                                size: 10.5,
                                color: p.muted,
                                maxLines: 1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        messageBlock(),
                      ],
                    ),
            ),
            if (hovered) ...[
              const SizedBox(width: 4),
              IconBtn(
                tooltip: 'Copy entry',
                icon: Icons.content_copy_rounded,
                size: 20,
                iconSize: 11.5,
                onClick: () =>
                    Clipboard.setData(ClipboardData(text: entry.plainLine)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
