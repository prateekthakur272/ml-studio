import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../components/buttons.dart';
import '../components/dot_pattern.dart';
import '../components/inspector.dart';
import '../components/layout.dart';
import '../components/modifiers.dart';
import '../components/text.dart';
import '../core/log.dart';
import '../core/persistence/project_folder.dart';
import '../features/models/model_list.dart';
import '../features/models/model_view.dart';
import '../features/models/models_controller.dart';
import '../features/models/node_inspector.dart';
import '../features/projects/project_explorer.dart';
import '../features/projects/project_views.dart';
import '../features/projects/projects_controller.dart';
import '../features/settings/runtime_view.dart';
import '../features/tasks/task_panel.dart';
import '../features/tasks/tasks_controller.dart';
import '../features/warnings/warnings_pane.dart';
import '../theme/theme.dart';
import 'window_manager.dart';

const _overviewTab = 'overview';

enum _RightPane { inspector, warnings }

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
  });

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
  _RightPane _rightPane = _RightPane.inspector;

  final List<String> _openTabs = [_overviewTab];
  String? _activeTab = _overviewTab;

  Project get _project => widget.project;
  ProjectsController get _projects => widget.projects;
  ModelsController get _models => widget.models;
  bool get _isMacDesktop => !kIsWeb && Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _models.load(_project.id);
    });
  }

  @override
  void didUpdateWidget(WorkspaceShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project.id != widget.project.id) {
      _openTabs
        ..clear()
        ..add(_overviewTab);
      _activeTab = _overviewTab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _models.load(_project.id);
      });
    }
  }

  /// The artifact shown by a tab, if it is a model tab.
  String? _artifactId(String? tab) =>
      tab != null && tab.startsWith(modelTabPrefix)
      ? tab.substring(modelTabPrefix.length)
      : null;

  String _title(String tab) {
    if (tab == _overviewTab) return 'Overview';
    if (tab == settingsTab) return 'Settings';
    final artifact = _artifactId(tab);
    return artifact == null
        ? _project.name
        : _models.entry(artifact)?.$1.displayName ?? '';
  }

  void _showTab(String tab) {
    setState(() {
      if (!_openTabs.contains(tab)) _openTabs.add(tab);
      _activeTab = tab;
    });
  }

  void _toggleRightPane(_RightPane pane) {
    setState(() {
      if (_showRight && _rightPane == pane) {
        _showRight = false;
      } else {
        _rightPane = pane;
        _showRight = true;
      }
    });
  }

  ProjectWarningsSnapshot _warningsSnapshot() =>
      ProjectWarningsSnapshot.collect(
        project: _project,
        models: _models,
        tasks: widget.tasks,
        log: widget.log,
        activeArtifactId: _artifactId(_activeTab),
      );

  void _closeTab(String tab) {
    final artifact = _artifactId(tab);
    if (artifact != null) _models.closeViewer(artifact);
    setState(() {
      final index = _openTabs.indexOf(tab);
      if (index < 0) return;
      _openTabs.removeAt(index);
      if (_activeTab == tab) {
        _activeTab = _openTabs.isEmpty
            ? null
            : _openTabs[index.clamp(0, _openTabs.length - 1)];
      }
    });
  }

  Future<void> _importModel() async {
    final path = await widget.pickModelFile();
    if (path == null || !mounted) return;
    final pal = context.pal;
    final copy = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Import ${p.basename(path)}',
        width: 460,
        onClose: () => Navigator.pop(context),
        actions: [
          Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
          Btn(
            label: 'Copy into project',
            outlined: true,
            onClick: () => Navigator.pop(context, true),
          ),
          Btn(
            label: 'Link to file',
            primary: true,
            onClick: () => Navigator.pop(context, false),
          ),
        ],
        child: T(
          'Link to the file where it is, or copy it into the project folder. '
          'The original is not modified either way.',
          size: 12.5,
          color: pal.muted,
          maxLines: 4,
        ),
      ),
    );
    if (copy == null) return;
    await _models.import(_project, path, copy: copy);
  }

  Future<void> _performDeleteProject() async {
    final models = _models.modelsOf(_project.id) ?? const [];
    if (await _projects.delete(_project.id)) {
      for (final (artifact, _) in models) {
        _models.closeViewer(artifact.id);
      }
      _models.forget(_project.id);
      await widget.tasks.refresh();
      _projects.closeActive();
    }
  }

  Color _workerColor(Pal p, WorkerState state) => switch (state) {
    WorkerState.ready => p.ok,
    WorkerState.failed => p.err,
    WorkerState.stopped => p.muted,
    WorkerState.starting || WorkerState.stopping => p.warn,
  };

  @override
  Widget build(BuildContext context) {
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
    const railWidth = 36.0;
    final maxSide = ((size.maxWidth - railWidth) * 0.3).clamp(
      0.0,
      double.infinity,
    );
    final left = _left.clamp(0.0, maxSide);
    final right = _right.clamp(0.0, maxSide);
    final bottom = _bottom.clamp(0.0, size.maxHeight * 0.6);
    final importing = _models.importing.contains(_project.id);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showLeft) ...[
          SizedBox(
            width: left,
            child: ProjectExplorer(
              project: _project,
              models: _models,
              activeTab: _activeTab ?? '',
              overviewTabId: _overviewTab,
              onOpenOverview: () => _showTab(_overviewTab),
              onOpenModel: (artifact) {
                _models.open(artifact);
                _showTab('$modelTabPrefix${artifact.id}');
              },
              onImportModel: _models.canImport && !importing
                  ? _importModel
                  : null,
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
            child: _rightPane == _RightPane.inspector
                ? _inspector(context)
                : _warningsPane(context),
          ),
        ],
        _rightToolbar(context),
      ],
    );
  }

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
              child: IgnorePointer(
                child: Center(
                  child: _TitleBreadcrumb(
                    segments: [
                      _project.name,
                      if (_activeTab case final tab?) _title(tab),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _warningsPane(BuildContext context) {
    final activeId = _artifactId(_activeTab);
    final activeName = activeId == null
        ? null
        : _models.entry(activeId)?.$1.displayName;
    return WarningsPane(
      snapshot: _warningsSnapshot(),
      activeModelName: activeName,
      onOpenModel: (artifact) {
        _models.open(artifact);
        _showTab('$modelTabPrefix${artifact.id}');
      },
      onOpenSettings: () => _showTab(settingsTab),
      onClose: () => setState(() => _showRight = false),
    );
  }

  Widget _rightToolbar(BuildContext context) {
    final p = context.pal;
    final runningTasks = widget.tasks.tasks.any((t) => !t.status.isTerminal);
    final warnings = _warningsSnapshot();
    final warningDotColor = warnings.errorCount > 0
        ? p.err
        : (warnings.warningCount > 0 ? p.warn : null);

    return DrawLeftBorder(
      color: p.border,
      child: Container(
        width: 36,
        color: p.panel,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            _toggle(
              'Toggle inspector pane',
              Icons.vertical_split_outlined,
              _showRight && _rightPane == _RightPane.inspector,
              () => _toggleRightPane(_RightPane.inspector),
              size: 28,
              iconSize: 15,
            ),
            const SizedBox(height: 4),
            _railBadgeButton(
              tooltip: 'Toggle warnings pane',
              icon: Icons.warning_amber_rounded,
              active: _showRight && _rightPane == _RightPane.warnings,
              dotColor: warningDotColor,
              count: warnings.totalCount,
              onClick: () => _toggleRightPane(_RightPane.warnings),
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
    int count = 0,
  }) {
    final p = context.pal;
    final badgeColor = dotColor ?? p.warn;
    final badgeFg = badgeColor.computeLuminance() > 0.42
        ? const Color(0xFF0B1220)
        : Colors.white;

    return IconBtn(
      tooltip: tooltip,
      size: 28,
      iconSize: 15,
      active: active,
      onClick: onClick,
      child: SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, size: 15, color: active ? p.accent : p.muted),
            if (count > 0)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 13,
                    minHeight: 12,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.panel, width: 1),
                  ),
                  child: T(
                    count > 99 ? '99+' : '$count',
                    size: 8.5,
                    weight: FontWeight.w700,
                    color: badgeFg,
                    maxLines: 1,
                  ),
                ),
              )
            else if (dotColor != null)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 13,
                    minHeight: 12,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.panel, width: 1),
                  ),
                  child: T(
                    count > 99 ? '99+' : '$count',
                    size: 8.5,
                    weight: FontWeight.w700,
                    color: badgeFg,
                    maxLines: 1,
                  ),
                ),
              )
            else if (dotColor != null)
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
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 400),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: p.panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border, width: 1),
                  ),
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
          DrawBottomBorder(
            color: p.border,
            child: Container(
              height: 36,
              color: p.sidebar,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final tab in _openTabs)
                    _TabPill(
                      key: ValueKey('tab-$tab'),
                      label: _title(tab),
                      icon: tab == settingsTab
                          ? Icons.settings_rounded
                          : tab == _overviewTab
                          ? Icons.dashboard_outlined
                          : Icons.account_tree_rounded,
                      selected: tab == active,
                      onSelect: () => _showTab(tab),
                      onClose: () => _closeTab(tab),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: viewer != null
                ? ModelView(key: ValueKey(active), controller: viewer)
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
                        ProjectView(
                          key: ValueKey(_project.id),
                          project: _project,
                          canDelete:
                              !widget.tasks.hasUnfinished(_project.id) &&
                              !_models.importing.contains(_project.id),
                          onDelete: _performDeleteProject,
                          onConfigSaved: () => setState(() {}),
                          models: ModelList(
                            project: _project,
                            models: _models,
                            pickModelFile: widget.pickModelFile,
                            onOpen: (artifact) {
                              _models.open(artifact);
                              _showTab('$modelTabPrefix${artifact.id}');
                            },
                            onRemoved: (id) => _closeTab('$modelTabPrefix$id'),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _inspector(BuildContext context) {
    final p = context.pal;
    final viewer = _models.viewer(_artifactId(_activeTab) ?? '');
    if (viewer != null) {
      return NodeInspector(
        controller: viewer,
        onClose: () => setState(() => _showRight = false),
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
            InspectorEntry(label: 'Import mode', value: cfg.defaultImportMode),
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

  Widget _statusBar(BuildContext context) {
    final p = context.pal;
    final state = widget.tasks.worker.state;
    final statusColor = _workerColor(p, state);
    final modelCount = _models.modelsOf(_project.id)?.length ?? 0;
    final themeMode = widget.themeController.mode;
    final themeIcon = switch (themeMode) {
      ThemeMode.system => Icons.brightness_auto_rounded,
      ThemeMode.dark => Icons.dark_mode_rounded,
      ThemeMode.light => Icons.light_mode_rounded,
    };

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
            const SizedBox(width: 4),
            IconBtn(
              icon: themeIcon,
              tooltip: 'Theme: ${themeMode.name} (click to cycle)',
              size: 20,
              iconSize: 13,
              color: p.muted,
              onClick: widget.themeController.cycle,
            ),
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
            const SizedBox(width: 10),
            StatusChip(
              label: 'worker ${state.name}',
              color: statusColor,
              tooltip: 'Open runtime settings',
              onTap: () => _showTab(settingsTab),
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleBreadcrumb extends StatelessWidget {
  const _TitleBreadcrumb({required this.segments});

  final List<String> segments;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 12,
                color: p.muted,
              ),
            ),
          Flexible(
            child: T(
              segments[i],
              size: 11.5,
              weight: i == segments.length - 1
                  ? FontWeight.w500
                  : FontWeight.w400,
              color: i == segments.length - 1 ? p.text : p.muted,
              maxLines: 1,
            ),
          ),
        ],
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelect,
    required this.onClose,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onSelect,
      builder: (context, hovered) {
        final bg = selected
            ? p.bg
            : (hovered ? p.hover.withValues(alpha: 0.7) : Colors.transparent);

        return Container(
          padding: const EdgeInsets.only(left: 12, right: 6),
          decoration: BoxDecoration(
            color: bg,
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
              Icon(icon, size: 13.5, color: selected ? p.accent : p.muted),
              const SizedBox(width: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: T(
                  label,
                  size: 12,
                  weight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? p.text : p.muted,
                  maxLines: 1,
                ),
              ),
              const SizedBox(width: 6),
              IconBtn(
                tooltip: 'Close tab',
                icon: Icons.close_rounded,
                size: 18,
                iconSize: 11.5,
                color: p.muted,
                onClick: onClose,
              ),
            ],
          ),
        );
      },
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
          width: horizontal ? 6 : null,
          height: horizontal ? null : 6,
          color: stripColor,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              opacity: active ? 1 : 0,
              child: Container(
                width: horizontal ? 2.5 : 28,
                height: horizontal ? 28 : 2.5,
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
