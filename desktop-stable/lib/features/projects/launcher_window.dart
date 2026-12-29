import 'dart:io' show Directory, Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../../app/app_services.dart';
import '../../app/commands/app_command.dart';
import '../../app/window_manager.dart';
import '../../components/buttons.dart';
import '../../components/context_menu.dart';
import '../../components/rename_dialog.dart';
import '../../components/dot_pattern.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../core/persistence/project_folder.dart';
import '../../theme/theme.dart';
import '../updates/status_bar_extras.dart';
import '../models/models_controller.dart';
import '../settings/runtime_view.dart';
import '../tasks/tasks_controller.dart';
import 'project_views.dart';
import 'projects_controller.dart';

/// VS Code-inspired Start Screen shown on launch when no project is open.
class LauncherWindow extends StatefulWidget {
  const LauncherWindow({
    super.key,
    required this.windowController,
    required this.projects,
    required this.tasks,
    required this.models,
    required this.pickDirectory,
    required this.themeController,
    this.initialSettings = false,
  });

  final DesktopWindowController windowController;
  final ProjectsController projects;
  final TasksController tasks;
  final ModelsController models;
  final DirectoryPicker pickDirectory;
  final ThemeController themeController;
  final bool initialSettings;

  @override
  State<LauncherWindow> createState() => _LauncherWindowState();
}

class _LauncherWindowState extends State<LauncherWindow> {
  final _searchController = TextEditingController();
  late bool _showSettings;
  String _query = '';
  String? _notice;

  bool get _isMacDesktop => !kIsWeb && Platform.isMacOS;

  VoidCallback? _removeCommands;

  @override
  void initState() {
    super.initState();
    _showSettings = widget.initialSettings;
    _removeCommands = AppServices.of(context).commands.registerAll({
      Cmd.projectNew: _openNewProjectDialog,
      Cmd.projectOpenFolder: _openExistingProject,
      Cmd.settings: () => setState(() => _showSettings = true),
    });
  }

  @override
  void didUpdateWidget(covariant LauncherWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSettings && !oldWidget.initialSettings) {
      _showSettings = true;
    }
  }

  @override
  void dispose() {
    _removeCommands?.call();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openNewProjectDialog() async {
    setState(() => _notice = null);
    await showDialog<void>(
      context: context,
      builder: (_) => NewProjectDialog(
        controller: widget.projects,
        pickDirectory: widget.pickDirectory,
      ),
    );
  }

  Future<void> _openExistingProject() async {
    setState(() => _notice = null);
    final selected = await widget.pickDirectory();
    if (selected == null || !mounted) return;
    final normalized = p.normalize(selected);

    for (final existing in widget.projects.projects) {
      if (p.normalize(existing.rootPath) == normalized) {
        await widget.projects.open(existing.id);
        return;
      }
    }

    final cfg = ProjectFolder.readSync(normalized);
    if (cfg.hasProjectManifest) {
      // The folder is a project this database has lost track of (a new
      // database, or a folder copied from another computer).
      await widget.projects.register(normalized);
      if (!mounted) return;
      final failure = widget.projects.error;
      if (failure != null) setState(() => _notice = failure.message);
      return;
    }

    if (!Directory(normalized).existsSync()) return;
    setState(() {
      _notice =
          'No ML Studio project found in "${p.basename(normalized)}". Use "New project" to initialize a project subfolder.';
    });
  }

  Future<void> _renameProject(Project project) => showRenameDialog(
    context,
    title: 'Rename project',
    current: project.name,
    note: 'Only the name changes. The project’s folder keeps its name.',
    onSubmit: (name) => widget.projects.rename(project.id, name),
  );

  /// What a right click on a recent project offers.
  void _projectMenu(Project project, Offset position) {
    final services = AppServices.of(context);
    showContextMenu(
      context,
      position,
      title: project.name,
      titleIcon: Icons.folder_rounded,
      [
        MenuAction(
          'Open',
          Icons.folder_open_rounded,
          () => widget.projects.open(project.id),
        ),
        MenuAction(
          'Rename…',
          Icons.drive_file_rename_outline_rounded,
          () => _renameProject(project),
        ),
        menuDivider,
        MenuAction(
          Platform.isMacOS
              ? 'Reveal in Finder'
              : Platform.isWindows
              ? 'Show in Explorer'
              : 'Show in file manager',
          Icons.folder_open_outlined,
          () => services.reveal(project.rootPath),
        ),
        MenuAction(
          'Copy path',
          Icons.content_copy_rounded,
          () => services.copyText(project.rootPath),
        ),
        menuDivider,
        MenuAction(
          'Remove from the list…',
          Icons.link_off_rounded,
          widget.tasks.hasUnfinished(project.id) ||
                  widget.models.importing.contains(project.id)
              ? null
              : () => _confirmDelete(project),
          danger: true,
          note: 'work is running',
        ),
      ],
    );
  }

  Future<void> _confirmDelete(Project project) async {
    final p = context.pal;
    final busy =
        widget.tasks.hasUnfinished(project.id) ||
        widget.models.importing.contains(project.id);
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Delete "${project.name}"?',
        width: 440,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(
            label: 'Keep project',
            onClick: () => Navigator.pop(context, false),
          ),
          Btn(
            label: 'Delete',
            primary: true,
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Illustration(IllustrationKind.warning, size: 72),
            const SizedBox(width: 14),
            Expanded(
              child: T(
                'The project and its task history are removed from ML Studio. '
                'Files in the project folder are not deleted.',
                size: 12.5,
                color: p.muted,
                maxLines: 4,
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed ?? false) {
      final models = widget.models.modelsOf(project.id) ?? const [];
      if (await widget.projects.delete(project.id)) {
        for (final (artifact, _) in models) {
          widget.models.closeViewer(artifact.id);
        }
        widget.models.forget(project.id);
        await widget.tasks.refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.projects,
        widget.tasks,
        widget.models,
        widget.themeController,
      ]),
      builder: (context, _) {
        final allProjects = widget.projects.projects;
        final q = _query.trim().toLowerCase();
        final visibleProjects = [
          for (final pr in allProjects)
            if (q.isEmpty ||
                pr.name.toLowerCase().contains(q) ||
                pr.rootPath.toLowerCase().contains(q))
              pr,
        ];

        return Scaffold(
          backgroundColor: pal.bg,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(context),
              if (widget.projects.error case final error?)
                _noticeBanner(
                  pal,
                  '${error.message} (ref ${error.diagnosticId})',
                )
              else if (_notice != null)
                _noticeBanner(
                  pal,
                  _notice!,
                  onDismiss: () => setState(() => _notice = null),
                ),
              Expanded(
                child: _showSettings
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DrawBottomBorder(
                            color: pal.border,
                            child: Container(
                              height: 36,
                              color: pal.panel,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  Btn(
                                    label: 'Start Page',
                                    icon: Icons.arrow_back_rounded,
                                    height: 26,
                                    outlined: true,
                                    fontSize: 11.5,
                                    onClick: () =>
                                        setState(() => _showSettings = false),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: RuntimeView(
                              worker: widget.tasks.worker,
                              themeController: widget.themeController,
                            ),
                          ),
                        ],
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          const Positioned.fill(
                            child: RepaintBoundary(
                              child: DotPatternBackground(),
                            ),
                          ),
                          Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 36,
                                vertical: 32,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 920,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        // The app icon, decoratively; the name follows.
                                        ExcludeSemantics(
                                          child: Image.asset(
                                            'assets/icon/app_icon.png',
                                            width: 60,
                                            height: 60,
                                            filterQuality: FilterQuality.medium,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const T(
                                                'ML Studio',
                                                size: 26,
                                                weight: FontWeight.w600,
                                              ),
                                              T(
                                                'Inspect, run, evaluate and chat with your models, on this computer',
                                                size: 13,
                                                color: pal.muted,
                                                maxLines: 2,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 36),
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        final wide =
                                            constraints.maxWidth >= 660;
                                        final startCol = _startColumn(context);
                                        final recentCol = _recentColumn(
                                          context,
                                          visibleProjects,
                                          allProjects.length,
                                        );
                                        if (!wide) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              startCol,
                                              const SizedBox(height: 28),
                                              recentCol,
                                            ],
                                          );
                                        }
                                        return Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(flex: 5, child: startCol),
                                            const SizedBox(width: 48),
                                            Expanded(flex: 6, child: recentCol),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              _statusBar(context, allProjects.length),
            ],
          ),
        );
      },
    );
  }

  Widget _topBar(BuildContext context) {
    final pal = context.pal;

    return DrawBottomBorder(
      color: pal.border,
      child: Container(
        height: 28,
        color: pal.panel,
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
                  child: T(
                    _showSettings ? 'Settings' : 'Start',
                    size: 11.5,
                    weight: FontWeight.w500,
                    color: pal.text,
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _noticeBanner(Pal pal, String text, {VoidCallback? onDismiss}) {
    return DrawBottomBorder(
      color: pal.border,
      child: Container(
        color: pal.panel,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: pal.accent),
            const SizedBox(width: 8),
            Expanded(child: T(text, size: 12, color: pal.text, maxLines: 2)),
            Btn(
              label: 'Dismiss',
              height: 24,
              outlined: true,
              onClick: onDismiss ?? widget.projects.clearError,
            ),
          ],
        ),
      ),
    );
  }

  Widget _startColumn(BuildContext context) {
    final pal = context.pal;
    final state = widget.tasks.worker.state;
    final canRun = state == WorkerState.ready;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const T('Start', size: 15.5, weight: FontWeight.w500),
        const SizedBox(height: 10),
        _StartLinkRow(
          icon: Icons.add_box_outlined,
          label: 'New project',
          subtitle: 'Create a project subfolder with .mlstudio config',
          onTap: _openNewProjectDialog,
        ),
        _StartLinkRow(
          icon: Icons.folder_open_outlined,
          label: 'Open Folder...',
          subtitle: 'Open an existing project folder',
          onTap: _openExistingProject,
        ),
        _StartLinkRow(
          icon: Icons.tune_rounded,
          label: 'Settings & Runtime...',
          subtitle: 'Inspect Python worker, capabilities & theme',
          onTap: () => setState(() => _showSettings = true),
        ),
        _StartLinkRow(
          icon: Icons.play_arrow_outlined,
          label: 'Run Worker Self-Test',
          subtitle: canRun
              ? 'Verify gRPC worker task execution'
              : 'Worker ${state.name} — open Settings for details',
          onTap: canRun
              ? () => widget.tasks.runSelfTest()
              : () => setState(() => _showSettings = true),
        ),
        const SizedBox(height: 24),
        const T('What you can do', size: 15.5, weight: FontWeight.w500),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: pal.border, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoBullet(
                icon: Icons.account_tree_outlined,
                title: 'Inspect',
                detail: 'Explore ONNX and TensorFlow Lite graphs node by node, or browse the tensors of SafeTensors, PyTorch, GGUF and NumPy files.',
              ),
              const SizedBox(height: 10),
              _InfoBullet(
                icon: Icons.play_circle_outline_rounded,
                title: 'Try',
                detail: 'Run a model on a picture, the camera or text in the Playground, with bounding boxes and tunable thresholds. Chat with GGUF language models.',
              ),
              const SizedBox(height: 10),
              _InfoBullet(
                icon: Icons.bar_chart_rounded,
                title: 'Evaluate',
                detail: 'Add a COCO, YOLO, Pascal VOC, class-folder or CSV dataset, browse it, and score a model on it with charts and comparisons.',
              ),
              const SizedBox(height: 10),
              _InfoBullet(
                icon: Icons.folder_special_outlined,
                title: 'Keep it in the project',
                detail: 'Models, datasets and runs belong to the project folder, so a folder opened on another computer brings its work with it.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _recentColumn(
    BuildContext context,
    List<Project> visible,
    int totalCount,
  ) {
    final pal = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const T('Recent Projects', size: 15.5, weight: FontWeight.w500),
            const SizedBox(width: 8),
            if (totalCount > 0) CountBadge(count: totalCount),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 32,
          decoration: BoxDecoration(
            color: pal.field,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: pal.border, width: 1),
          ),
          child: Row(
            children: [
              const SizedBox(width: 10),
              Icon(Icons.search_rounded, size: 14, color: pal.muted),
              const SizedBox(width: 7),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  style: TextStyle(fontSize: 12, color: pal.text),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search recent projects...',
                    hintStyle: TextStyle(fontSize: 12, color: pal.muted),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (_query.isNotEmpty)
                IconBtn(
                  tooltip: 'Clear search',
                  icon: Icons.close_rounded,
                  size: 24,
                  iconSize: 12,
                  onClick: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (visible.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pal.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Illustration(
                  totalCount == 0
                      ? IllustrationKind.empty
                      : IllustrationKind.noResults,
                  size: 72,
                ),
                const SizedBox(height: 8),
                T(
                  totalCount == 0
                      ? 'No projects yet.'
                      : 'No matching recent projects.',
                  size: 13,
                  weight: FontWeight.w500,
                  color: pal.text,
                ),
                const SizedBox(height: 4),
                T(
                  totalCount == 0
                      ? 'Select "New project" under Start to create a project folder.'
                      : 'Try clearing the search query.',
                  size: 12,
                  color: pal.muted,
                ),
              ],
            ),
          )
        else
          Container(
            constraints: const BoxConstraints(maxHeight: 380),
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pal.border, width: 1),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              itemCount: visible.length,
              separatorBuilder: (_, _) => const SizedBox(height: 2),
              itemBuilder: (context, index) {
                final project = visible[index];
                return _RecentProjectRow(
                  project: project,
                  onOpen: () => widget.projects.open(project.id),
                  onDelete: () => _confirmDelete(project),
                  onMenu: (position) => _projectMenu(project, position),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _statusBar(BuildContext context, int projectCount) {
    final pal = context.pal;
    return DrawTopBorder(
      color: pal.border,
      child: Container(
        height: 24,
        color: pal.panel,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            IconBtn(
              tooltip: 'Settings',
              icon: Icons.settings_outlined,
              size: 20,
              iconSize: 12.5,
              active: _showSettings,
              onClick: () => setState(() => _showSettings = !_showSettings),
            ),
            const StatusBarExtras(),
            const SizedBox(width: 12),
            Expanded(
              child: T(
                '$projectCount recent project${projectCount == 1 ? '' : 's'}',
                size: 11,
                color: pal.muted,
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartLinkRow extends StatelessWidget {
  const _StartLinkRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: hovered ? pal.panel : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: hovered
                  ? pal.accent.withValues(alpha: 0.4)
                  : Colors.transparent,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: pal.accent.withValues(alpha: hovered ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Center(child: Icon(icon, size: 15, color: pal.accent)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      label,
                      size: 13.5,
                      weight: FontWeight.w500,
                      color: pal.accent,
                    ),
                    const SizedBox(height: 1),
                    T(subtitle, size: 11.5, color: pal.muted, maxLines: 1),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoBullet extends StatelessWidget {
  const _InfoBullet({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: pal.accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              T(title, size: 12.5, weight: FontWeight.w600),
              const SizedBox(height: 2),
              T(detail, size: 11.5, color: pal.muted, maxLines: 3),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecentProjectRow extends StatelessWidget {
  const _RecentProjectRow({
    required this.project,
    required this.onOpen,
    required this.onDelete,
    required this.onMenu,
  });

  final Project project;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  /// A right click, with where it was.
  final void Function(Offset position) onMenu;

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final initial = project.name.trim().isEmpty
        ? 'M'
        : project.name.trim()[0].toUpperCase();
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onOpen,
      onSecondaryTapUp: (details) => onMenu(details.globalPosition),
      builder: (context, hovered) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: hovered ? pal.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: hovered
                      ? pal.accent.withValues(alpha: 0.16)
                      : pal.field,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: hovered
                        ? pal.accent.withValues(alpha: 0.45)
                        : pal.border,
                    width: 1,
                  ),
                ),
                child: Center(
                  child: T(
                    initial,
                    size: 12,
                    weight: FontWeight.w700,
                    color: hovered ? pal.accent : pal.muted,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      project.name,
                      size: 13,
                      weight: FontWeight.w500,
                      color: hovered ? pal.accent : pal.text,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 1),
                    MonoText(
                      project.rootPath,
                      size: 11,
                      color: pal.muted,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (hovered)
                IconBtn(
                  tooltip: 'Remove from recents',
                  icon: Icons.close_rounded,
                  size: 22,
                  iconSize: 13,
                  onClick: onDelete,
                )
              else
                T(
                  _relativeTime(project.updatedAt),
                  size: 10.5,
                  color: pal.muted,
                ),
            ],
          ),
        );
      },
    );
  }
}
