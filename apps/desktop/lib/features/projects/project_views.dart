import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as path;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../core/persistence/project_folder.dart';
import '../../core/persistence/sqlite_repositories.dart';
import '../../theme/theme.dart';
import 'projects_controller.dart';

/// Returns a folder chosen by the user, or null if dismissed.
typedef DirectoryPicker = Future<String?> Function();

class NewProjectDialog extends StatefulWidget {
  const NewProjectDialog({
    super.key,
    required this.controller,
    required this.pickDirectory,
  });

  final ProjectsController controller;
  final DirectoryPicker pickDirectory;

  @override
  State<NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<NewProjectDialog> {
  final _name = TextEditingController();
  String? _folder;
  AppError? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_onNameChanged);
  }

  void _onNameChanged() => setState(() {});

  @override
  void dispose() {
    _name.removeListener(_onNameChanged);
    _name.dispose();
    super.dispose();
  }

  String? get _resolvedPreview {
    final folder = _folder;
    if (folder == null) return null;
    final raw = _name.text.trim();
    if (raw.isEmpty) return path.join(folder, '<project-name>');
    try {
      return path.join(
        folder,
        SqliteProjectRepository.sanitizeSubfolderName(raw),
      );
    } on AppError {
      return path.join(folder, '<project-name>');
    }
  }

  Future<void> _create() async {
    setState(() => _saving = true);
    final created = await widget.controller.create(_name.text, _folder ?? '');
    if (!mounted) return;
    if (created) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = widget.controller.error;
      });
      widget.controller.clearError();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final preview = _resolvedPreview;
    return ModalScaffold(
      title: 'New project',
      width: 460,
      onClose: () => Navigator.pop(context),
      actions: [
        Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
        Btn(label: 'Create', primary: true, onClick: _saving ? null : _create),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          T('Project Name', size: 12, weight: FontWeight.w600, color: p.muted),
          const SizedBox(height: 6),
          CompactTextField(
            controller: _name,
            autofocus: true,
            hintText: 'e.g. Vision Classifier',
            onSubmitted: (_) => _saving ? null : _create(),
          ),
          const SizedBox(height: 16),
          T(
            'Project Directory',
            size: 12,
            weight: FontWeight.w600,
            color: p.muted,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  alignment: Alignment.centerLeft,
                  child: preview == null
                      ? T('No folder chosen', size: 12, color: p.muted)
                      : MonoText(preview, size: 11.5, color: p.text),
                ),
              ),
              const SizedBox(width: 8),
              Btn(
                label: 'Choose folder',
                icon: Icons.folder_open_rounded,
                outlined: true,
                onClick: () async {
                  final folder = await widget.pickDirectory();
                  if (folder != null && mounted) {
                    setState(() => _folder = folder);
                  }
                },
              ),
            ],
          ),
          if (_error case final error?)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.err.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.err.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, size: 14, color: p.err),
                  const SizedBox(width: 8),
                  Expanded(
                    child: T(
                      '${error.message} (ref ${error.diagnosticId})',
                      size: 12,
                      color: p.err,
                      maxLines: 3,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class ProjectView extends StatefulWidget {
  const ProjectView({
    super.key,
    required this.project,
    required this.onDelete,
    required this.canDelete,
    required this.models,
    this.onConfigSaved,
  });

  final Project project;
  final VoidCallback onDelete;
  final bool canDelete;
  final Widget models;
  final VoidCallback? onConfigSaved;

  @override
  State<ProjectView> createState() => _ProjectViewState();
}

class _ProjectViewState extends State<ProjectView> {
  late ProjectConfigData _config;
  late final TextEditingController _description;
  late String _defaultFormat;
  late String _defaultImportMode;
  late bool _copyExternalData;
  late bool _showWarnings;
  late bool _autoFitOnOpen;
  Timer? _debounce;

  Project get project => widget.project;

  @override
  void initState() {
    super.initState();
    _description = TextEditingController();
    _reloadConfig();
  }

  @override
  void didUpdateWidget(ProjectView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project.id != widget.project.id ||
        oldWidget.project.rootPath != widget.project.rootPath) {
      if (_debounce?.isActive ?? false) {
        _debounce?.cancel();
        unawaited(_writeSettings(oldWidget.project));
      } else {
        _debounce?.cancel();
      }
      _debounce = null;
      _reloadConfig();
    }
  }

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) {
      _debounce?.cancel();
      unawaited(_writeSettings(project));
    } else {
      _debounce?.cancel();
    }
    _description.dispose();
    super.dispose();
  }

  Future<void> _writeSettings(Project target) => ProjectFolder.saveSettings(
    target,
    description: _description.text,
    defaultFormat: _defaultFormat,
    defaultImportMode: _defaultImportMode,
    copyExternalData: _copyExternalData,
    showWarnings: _showWarnings,
    autoFitOnOpen: _autoFitOnOpen,
  );

  void _reloadConfig() {
    _config = ProjectFolder.readSync(project.rootPath);
    _description.text = _config.description;
    _defaultFormat = _config.defaultFormat;
    _defaultImportMode = _config.defaultImportMode;
    _copyExternalData = _config.copyExternalData;
    _showWarnings = _config.showWarnings;
    _autoFitOnOpen = _config.autoFitOnOpen;
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _persistConfig);
  }

  void _updateAndSave(VoidCallback apply) {
    setState(apply);
    _persistConfig();
  }

  Future<void> _persistConfig() async {
    _debounce?.cancel();
    _debounce = null;
    if (!mounted) return;
    final targetProject = project;
    await _writeSettings(targetProject);
    if (!mounted || project.id != targetProject.id) return;
    setState(() => _config = ProjectFolder.readSync(targetProject.rootPath));
    widget.onConfigSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: p.panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: p.accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Icon(
                              Icons.folder_rounded,
                              size: 20,
                              color: p.accent,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                T(
                                  project.name,
                                  size: 17,
                                  weight: FontWeight.w700,
                                  color: p.text,
                                ),
                                const SizedBox(height: 3),
                                MonoText(
                                  project.rootPath,
                                  size: 12,
                                  color: p.muted,
                                  selectable: true,
                                ),
                                if (_config.description.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  T(
                                    _config.description,
                                    size: 12.5,
                                    color: p.muted,
                                    maxLines: 2,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      Btn(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete project',
                        outlined: true,
                        danger: true,
                        onClick: widget.canDelete
                            ? () => _confirm(context)
                            : null,
                      ),
                    ],
                  ),
                ),
                if (!widget.canDelete)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, left: 4),
                    child: T(
                      'Wait for this project\'s work to finish before deleting.',
                      size: 12,
                      color: p.warn,
                    ),
                  ),
                const SizedBox(height: 20),
                widget.models,
                const SizedBox(height: 22),
                _configSection(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _configSection(BuildContext context) {
    final p = context.pal;
    final meta = [
      ('Project ID', project.id),
      ('Folder', project.rootPath),
      ('Artifacts', ProjectFolder.artifactsPath(project.rootPath)),
      ('Schema version', '${project.schemaVersion}'),
      ('Created', '${project.createdAt.toLocal()}'),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const T(
            'Project Configuration & Properties',
            size: 14,
            weight: FontWeight.w600,
            maxLines: 2,
          ),
          const SizedBox(height: 14),
          T('Description', size: 12, weight: FontWeight.w600, color: p.muted),
          const SizedBox(height: 6),
          CompactTextField(
            controller: _description,
            hintText: 'Notes about this project',
            onChanged: (_) => _scheduleSave(),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 540;
              final importCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  T(
                    'Default Import Mode',
                    size: 12,
                    weight: FontWeight.w600,
                    color: p.muted,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _ChoiceButton(
                          label: 'Link to file',
                          selected: _defaultImportMode == 'link',
                          onTap: () =>
                              _updateAndSave(() => _defaultImportMode = 'link'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ChoiceButton(
                          label: 'Copy into artifacts',
                          selected: _defaultImportMode == 'copy',
                          onTap: () =>
                              _updateAndSave(() => _defaultImportMode = 'copy'),
                        ),
                      ),
                    ],
                  ),
                ],
              );
              final formatCol = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  T(
                    'Default Model Format',
                    size: 12,
                    weight: FontWeight.w600,
                    color: p.muted,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final fmt in ['onnx', 'safetensors', 'pytorch']) ...[
                        Expanded(
                          child: _ChoiceButton(
                            label: fmt,
                            selected: _defaultFormat == fmt,
                            onTap: () =>
                                _updateAndSave(() => _defaultFormat = fmt),
                          ),
                        ),
                        if (fmt != 'pytorch') const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ],
              );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [importCol, const SizedBox(height: 14), formatCol],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: importCol),
                  const SizedBox(width: 14),
                  Expanded(child: formatCol),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _ToggleRow(
            label: 'Copy external tensor data on import',
            value: _copyExternalData,
            onChanged: (v) => _updateAndSave(() => _copyExternalData = v),
          ),
          const SizedBox(height: 8),
          _ToggleRow(
            label: 'Show IR warnings banner',
            value: _showWarnings,
            onChanged: (v) => _updateAndSave(() => _showWarnings = v),
          ),
          const SizedBox(height: 8),
          _ToggleRow(
            label: 'Auto-fit graph on open',
            value: _autoFitOnOpen,
            onChanged: (v) => _updateAndSave(() => _autoFitOnOpen = v),
          ),
          const SizedBox(height: 16),
          const SectionTitle('PROJECT METADATA'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (label, value) in meta) _propChip(p, label, value),
            ],
          ),
        ],
      ),
    );
  }

  Widget _propChip(Pal p, String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: p.field,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: p.border, width: 1),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: T('$label: ', size: 11.5, color: p.muted, maxLines: 1)),
        Flexible(
          child: MonoText(
            value,
            size: 11.5,
            color: p.text,
            weight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );

  Future<void> _confirm(BuildContext context) async {
    final p = context.pal;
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
        child: T(
          'The project and its task history are removed from ML Studio. '
          'Files in the project folder are not deleted.',
          size: 12.5,
          color: p.muted,
          maxLines: 4,
        ),
      ),
    );
    if (confirmed ?? false) widget.onDelete();
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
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
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? p.accent.withValues(alpha: 0.14)
              : (hovered ? p.hover : p.field),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? p.accent : p.border,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: T(
          label,
          size: 12,
          weight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? p.accent : p.text,
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: () => onChanged(!value),
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: hovered ? p.hover : p.field,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.border, width: 1),
        ),
        child: Row(
          children: [
            Expanded(child: T(label, size: 12.5)),
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: value ? p.accent : p.panel,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: value ? p.accent : p.border,
                  width: 1.2,
                ),
              ),
              child: value
                  ? Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: p.accent.computeLuminance() > 0.42
                          ? const Color(0xFF0B1220)
                          : Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
