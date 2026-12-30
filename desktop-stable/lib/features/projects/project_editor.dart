import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../core/persistence/project_folder.dart';
import '../../theme/theme.dart';
import '../datasets/datasets_controller.dart';
import '../models/model_list.dart' show formatBytes;
import '../models/models_controller.dart';
import '../packages/packages_controller.dart';
import '../playground/playground_widgets.dart' show NoteBox, NoteKind;

/// A call to the host (`HostClient.call`), so tests can answer it.
typedef ProjectHostCall = Future<Object?> Function(
  String command,
  Map<String, Object?> args,
);

const projectEditorTab = 'project-editor';

/// The sections of the project editor, in the order of its tab bar.
enum ProjectSection {
  general('General', Icons.tune_rounded),
  python('Python', Icons.terminal_rounded),
  data('Data', Icons.dataset_outlined),
  sandbox('Sandbox', Icons.shield_outlined),
  artifacts('Artifacts', Icons.inventory_2_outlined);

  const ProjectSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The project as one editor with a tab bar, like a build system's project settings: what the project is, which Python it
/// runs on, the data it can read, what its code may do, and what it keeps. `projectspec.json` is changed here and
/// never opened.
class ProjectEditor extends StatefulWidget {
  const ProjectEditor({
    super.key,
    required this.project,
    required this.models,
    required this.canDelete,
    required this.onDelete,
    this.datasets,
    this.packages,
    this.hostCall,
    this.sandbox,
    this.onRename,
    this.onOpenEnvironment,
    this.onImportModel,
    this.onAddDataset,
    this.onConfigSaved,
    this.pickFolder,
    this.initial = ProjectSection.general,
    this.onSectionChanged,
  });

  final Project project;
  final ModelsController models;
  final DatasetsController? datasets;
  final PackagesController? packages;

  /// The host, for the data a project mounts; without it the datasets are read from [datasets] and folders are not offered.
  final ProjectHostCall? hostCall;

  /// The project's sandbox settings, when given.
  final Widget? sandbox;
  final bool canDelete;
  final VoidCallback onDelete;
  final VoidCallback? onRename;
  final VoidCallback? onOpenEnvironment;
  final VoidCallback? onImportModel;
  final VoidCallback? onAddDataset;
  final VoidCallback? onConfigSaved;
  final Future<String?> Function()? pickFolder;
  final ProjectSection initial;
  final ValueChanged<ProjectSection>? onSectionChanged;

  @override
  State<ProjectEditor> createState() => _ProjectEditorState();
}

class _MountRow {
  const _MountRow(this.name, this.path, this.exists);
  final String name;
  final String path;
  final bool exists;
}

class _ProjectEditorState extends State<ProjectEditor> {
  late ProjectSection _section = widget.initial;
  late ProjectConfigData _config;
  late final TextEditingController _description;
  late String _defaultFormat;
  String? _pythonVersion;
  late bool _copyExternalData;
  late bool _showWarnings;
  late bool _autoFitOnOpen;
  Timer? _debounce;

  List<_MountRow> _datasetMounts = const [];
  List<_MountRow> _folderMounts = const [];
  String? _problem;

  Project get project => widget.project;

  @override
  void initState() {
    super.initState();
    _description = TextEditingController();
    _reload();
    unawaited(widget.packages?.load(project));
    unawaited(_readMounts());
  }

  @override
  void didUpdateWidget(ProjectEditor old) {
    super.didUpdateWidget(old);
    if (old.project.id != project.id ||
        old.project.rootPath != project.rootPath) {
      if (_debounce?.isActive ?? false) unawaited(_write(old.project));
      _debounce?.cancel();
      _reload();
      unawaited(_readMounts());
    }
  }

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) unawaited(_write(project));
    _debounce?.cancel();
    _description.dispose();
    super.dispose();
  }

  void _reload() {
    _config = ProjectFolder.readSync(project.rootPath);
    _description.text = _config.description;
    _defaultFormat = _config.defaultFormat;
    _pythonVersion = _config.pythonVersion;
    _copyExternalData = _config.copyExternalData;
    _showWarnings = _config.showWarnings;
    _autoFitOnOpen = _config.autoFitOnOpen;
  }

  Future<void> _write(Project target) => ProjectFolder.saveSettings(
    target,
    description: _description.text,
    defaultFormat: _defaultFormat,
    pythonVersion: _pythonVersion,
    copyExternalData: _copyExternalData,
    showWarnings: _showWarnings,
    autoFitOnOpen: _autoFitOnOpen,
  );

  void _typed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _persist);
  }

  void _change(VoidCallback apply) {
    setState(apply);
    unawaited(_persist());
  }

  Future<void> _persist() async {
    _debounce?.cancel();
    _debounce = null;
    if (!mounted) return;
    final target = project;
    await _write(target);
    if (!mounted || project.id != target.id) return;
    setState(() => _config = ProjectFolder.readSync(target.rootPath));
    widget.onConfigSaved?.call();
  }

  // -- data ------------------------------------------------------------------

  Future<List<_MountRow>> _listMounts(String command) async {
    final call = widget.hostCall;
    if (call == null) return const [];
    final found = await call(command, {'projectId': project.id}) as List;
    return [
      for (final m in found.cast<Map>())
        _MountRow('${m['name']}', '${m['path']}', m['exists'] != false),
    ];
  }

  Future<void> _readMounts() async {
    try {
      final datasets = await _listMounts('dataset_mounts');
      final folders = await _listMounts('directory_mounts');
      if (!mounted) return;
      setState(() {
        _datasetMounts = datasets;
        _folderMounts = folders;
      });
    } on Object catch (failure) {
      if (mounted) setState(() => _problem = '$failure');
    }
  }

  Future<void> _mount(String command, Map<String, Object?> args) async {
    try {
      await widget.hostCall!(command, {'projectId': project.id, ...args});
      setState(() => _problem = null);
    } on Object catch (failure) {
      setState(() => _problem = _words(failure));
    }
    await _readMounts();
    await widget.datasets?.load(project.id);
  }

  static String _words(Object failure) =>
      failure is AppError ? failure.message : '$failure';

  Future<void> _addFolder() async {
    final path = await (widget.pickFolder ?? getDirectoryPath)();
    if (path == null) return;
    await _mount('directory_mount', {'path': path});
  }

  // -- the tab bar ------------------------------------------------------------

  Widget _tabs(Pal p) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    decoration: BoxDecoration(
      color: p.panel,
      border: Border(bottom: BorderSide(color: p.border)),
    ),
    child: Row(
      children: [
        for (final s in ProjectSection.values)
          HoverBuilder(
            key: ValueKey('project-section-${s.name}'),
            cursor: SystemMouseCursors.click,
            onTap: () {
              setState(() => _section = s);
              widget.onSectionChanged?.call(s);
            },
            builder: (context, hovered) => Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: _section == s ? p.accent : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    s.icon,
                    size: 14,
                    color: _section == s ? p.accent : p.muted,
                  ),
                  const SizedBox(width: 6),
                  T(
                    s.label,
                    size: 12.5,
                    weight: _section == s ? FontWeight.w600 : FontWeight.w500,
                    color: _section == s
                        ? p.text
                        : (hovered ? p.text : p.muted),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.models,
        ?widget.datasets,
        ?widget.packages,
      ]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            color: p.panel,
            child: Row(
              children: [
                Icon(Icons.folder_rounded, size: 20, color: p.accent),
                const SizedBox(width: 10),
                Flexible(
                  child: T(
                    project.name,
                    size: 17,
                    weight: FontWeight.w700,
                    maxLines: 1,
                  ),
                ),
                if (widget.onRename != null)
                  IconBtn(
                    key: const ValueKey('rename-project'),
                    tooltip: 'Rename the project',
                    icon: Icons.drive_file_rename_outline_rounded,
                    size: 24,
                    iconSize: 14,
                    onClick: widget.onRename,
                  ),
              ],
            ),
          ),
          _tabs(p),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(22),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: switch (_section) {
                        ProjectSection.general => _general(p),
                        ProjectSection.python => _python(p),
                        ProjectSection.data => _data(p),
                        ProjectSection.sandbox => _sandbox(p),
                        ProjectSection.artifacts => _artifacts(p),
                      },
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

  // -- the sections -----------------------------------------------------------

  Widget _card(Pal p, {required List<Widget> children}) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: p.panel,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: p.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _heading(Pal p, String text, {String? note}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        T(text, size: 13, weight: FontWeight.w600),
        if (note != null) T(note, size: 11.5, color: p.muted, maxLines: 3),
      ],
    ),
  );

  Widget _choices(
    List<(String?, String)> items,
    String? current,
    void Function(String?) pick, {
    String key = 'choice',
  }) => Row(
    children: [
      for (final (i, (value, label)) in items.indexed) ...[
        Expanded(
          child: _ChoiceButton(
            key: ValueKey('$key-${value ?? 'default'}'),
            label: label,
            selected: current == value,
            onTap: () => pick(value),
          ),
        ),
        if (i != items.length - 1) const SizedBox(width: 6),
      ],
    ],
  );

  List<Widget> _general(Pal p) {
    final meta = [
      ('Folder', project.rootPath),
      ('Created', '${project.createdAt.toLocal()}'.split('.').first),
    ];
    return [
      _card(
        p,
        children: [
          _heading(p, 'Description'),
          CompactTextField(
            key: const ValueKey('project-description'),
            controller: _description,
            hintText: 'Notes about this project',
            onChanged: (_) => _typed(),
          ),
          const SizedBox(height: 14),
          _heading(
            p,
            'Default model format',
            note: 'What importing a model makes when the file offers a choice.',
          ),
          _choices(
            const [
              ('onnx', 'onnx'),
              ('safetensors', 'safetensors'),
              ('pytorch', 'pytorch'),
            ],
            _defaultFormat,
            (v) => _change(() => _defaultFormat = v!),
            key: 'format',
          ),
        ],
      ),
      _card(
        p,
        children: [
          _heading(p, 'Behaviour'),
          _ToggleRow(
            label: 'Copy external tensor data on import',
            value: _copyExternalData,
            onChanged: (v) => _change(() => _copyExternalData = v),
          ),
          const SizedBox(height: 8),
          _ToggleRow(
            label: 'Show IR warnings banner',
            value: _showWarnings,
            onChanged: (v) => _change(() => _showWarnings = v),
          ),
          const SizedBox(height: 8),
          _ToggleRow(
            label: 'Auto-fit graph on open',
            value: _autoFitOnOpen,
            onChanged: (v) => _change(() => _autoFitOnOpen = v),
          ),
        ],
      ),
      _card(
        p,
        children: [
          _heading(p, 'Location'),
          for (final (label, value) in meta)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 70,
                    child: T(label, size: 12, color: p.muted),
                  ),
                  Expanded(child: MonoText(value, size: 12)),
                ],
              ),
            ),
        ],
      ),
      _card(
        p,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      'Delete this project',
                      size: 13,
                      color: p.err,
                      weight: FontWeight.w600,
                    ),
                    const SizedBox(height: 2),
                    T(
                      widget.canDelete
                          ? 'Forgets the project. Its folder and files stay on disk, and opening the folder brings it back.'
                          : "Wait for this project's work to finish first.",
                      size: 12,
                      color: widget.canDelete ? p.muted : p.warn,
                      maxLines: 3,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Btn(
                key: const ValueKey('delete-project'),
                icon: Icons.delete_outline_rounded,
                label: 'Delete project',
                outlined: true,
                danger: true,
                onClick: widget.canDelete
                    ? () => _confirmDelete(context)
                    : null,
              ),
            ],
          ),
        ],
      ),
    ];
  }

  List<Widget> _python(Pal p) {
    final state = widget.packages?.of(project);
    return [
      _card(
        p,
        children: [
          _heading(
            p,
            'Python version',
            note: 'The version the project’s environment is made with. “default” is the app’s choice.',
          ),
          _choices(
            const [
              (null, 'default'),
              ('3.11', '3.11'),
              ('3.12', '3.12'),
              ('3.13', '3.13'),
            ],
            _pythonVersion,
            (v) => _change(() => _pythonVersion = v),
            key: 'python',
          ),
        ],
      ),
      if (state != null || widget.onOpenEnvironment != null)
        _card(
          p,
          children: [
            _heading(p, 'Environment'),
            if (state == null)
              T(
                'The packages and the Python itself are managed in the Environment tab.',
                size: 12,
                color: p.muted,
                maxLines: 2,
              )
            else if (!state.loaded)
              T('Reading the environment…', size: 12, color: p.muted)
            else if (!state.ready)
              T(
                'This project has no environment yet. It is made the first time code needs it, or from the Environment tab.',
                size: 12,
                color: p.muted,
                maxLines: 3,
              )
            else ...[
              Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: T('Python', size: 12, color: p.muted),
                  ),
                  T(
                    state.pythonVersion.isEmpty ? 'ready' : state.pythonVersion,
                    size: 12,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: T('Packages', size: 12, color: p.muted),
                  ),
                  T('${state.packages.length}', size: 12),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: T('Location', size: 12, color: p.muted),
                  ),
                  Expanded(child: MonoText(state.python, size: 11.5)),
                ],
              ),
            ],
            if (widget.onOpenEnvironment != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Btn(
                  key: const ValueKey('open-environment'),
                  label: 'Open Environment',
                  icon: Icons.inventory_2_outlined,
                  outlined: true,
                  onClick: widget.onOpenEnvironment,
                ),
              ),
            ],
          ],
        ),
    ];
  }

  Widget _mountRow(
    Pal p,
    _MountRow m, {
    required VoidCallback onRemove,
    String? removeKey,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: p.field,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: p.border),
    ),
    child: Row(
      children: [
        Icon(
          m.exists ? Icons.folder_outlined : Icons.link_off_rounded,
          size: 15,
          color: m.exists ? p.muted : p.err,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              T(m.name, size: 12.5, weight: FontWeight.w600),
              MonoText(m.path, size: 11, color: p.muted),
              if (!m.exists)
                T('The folder is not there.', size: 11, color: p.err),
            ],
          ),
        ),
        IconBtn(
          key: removeKey == null ? null : ValueKey(removeKey),
          tooltip: 'Remove from the project (the folder stays)',
          icon: Icons.close_rounded,
          size: 22,
          iconSize: 13,
          onClick: onRemove,
        ),
      ],
    ),
  );

  List<Widget> _data(Pal p) {
    final canMount = widget.hostCall != null;
    // Without the host, the datasets are what the controller read.
    final datasets = canMount
        ? _datasetMounts
        : [
            for (final d
                in widget.datasets?.datasetsOf(project.id) ?? const <Dataset>[])
              _MountRow(d.name, d.path, true),
          ];
    return [
      _card(
        p,
        children: [
          Row(
            children: [
              Expanded(
                child: _heading(
                  p,
                  'Datasets',
                  note: 'Read from where they are; never copied into the project.',
                ),
              ),
              Btn(
                key: const ValueKey('add-dataset'),
                label: 'Add dataset…',
                icon: Icons.add_rounded,
                outlined: true,
                onClick: widget.onAddDataset,
              ),
            ],
          ),
          if (datasets.isEmpty)
            T('No datasets yet.', size: 12, color: p.muted)
          else
            for (final m in datasets)
              _mountRow(
                p,
                m,
                removeKey: 'remove-dataset-${m.name}',
                onRemove: canMount
                    ? () => _mount('dataset_unmount', {'name': m.name})
                    : () {
                        final found = widget.datasets
                            ?.datasetsOf(project.id)
                            ?.where((d) => d.name == m.name);
                        if (found != null && found.isNotEmpty) {
                          unawaited(
                            widget.datasets!.remove(project.id, found.first.id),
                          );
                        }
                      },
              ),
        ],
      ),
      if (canMount)
        _card(
          p,
          children: [
            Row(
              children: [
                Expanded(
                  child: _heading(
                    p,
                    'Folders for notebooks',
                    note: 'Sample data a notebook can read by name. Listed in MLSTUDIO_DIRECTORIES.',
                  ),
                ),
                Btn(
                  key: const ValueKey('add-folder'),
                  label: 'Add folder…',
                  icon: Icons.add_rounded,
                  outlined: true,
                  onClick: _addFolder,
                ),
              ],
            ),
            if (_folderMounts.isEmpty)
              T('No folders yet.', size: 12, color: p.muted)
            else
              for (final m in _folderMounts)
                _mountRow(
                  p,
                  m,
                  removeKey: 'remove-folder-${m.name}',
                  onRemove: () => _mount('directory_unmount', {'name': m.name}),
                ),
          ],
        ),
      if (_problem != null) NoteBox(_problem!, kind: NoteKind.error),
    ];
  }

  List<Widget> _sandbox(Pal p) => [
    if (widget.sandbox != null)
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: p.border),
        ),
        child: widget.sandbox,
      )
    else
      T(
        'Sandbox settings are part of notebooks, which this build does not have.',
        size: 12,
        color: p.muted,
      ),
  ];

  List<Widget> _artifacts(Pal p) {
    final all = widget.models.modelsOf(project.id) ?? const <ModelEntry>[];
    Widget group(String title, List<ModelEntry> entries, String empty) => _card(
      p,
      children: [
        Row(
          children: [
            Expanded(child: _heading(p, title)),
            if (title == 'Models')
              Btn(
                key: const ValueKey('import-model'),
                label: 'Import…',
                icon: Icons.file_open_outlined,
                outlined: true,
                onClick: widget.onImportModel,
              ),
          ],
        ),
        if (entries.isEmpty)
          T(empty, size: 12, color: p.muted)
        else
          for (final (artifact, _) in entries)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(
                    artifact.artifactKind == 'weights_only'
                        ? Icons.data_array_rounded
                        : Icons.account_tree_rounded,
                    size: 15,
                    color: artifact.availabilityStatus == 'missing'
                        ? p.err
                        : p.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        T(
                          artifact.displayName,
                          size: 12.5,
                          weight: FontWeight.w600,
                        ),
                        MonoText(
                          Uri.parse(artifact.uri).toFilePath(),
                          size: 11,
                          color: p.muted,
                        ),
                      ],
                    ),
                  ),
                  T(
                    formatBytes(artifact.sizeBytes),
                    size: 11.5,
                    color: p.muted,
                  ),
                  const SizedBox(width: 6),
                  IconBtn(
                    key: ValueKey('remove-artifact-${artifact.id}'),
                    tooltip: 'Remove from the project (the file stays)',
                    icon: Icons.close_rounded,
                    size: 22,
                    iconSize: 13,
                    onClick: () =>
                        widget.models.remove(project.id, artifact.id),
                  ),
                ],
              ),
            ),
      ],
    );
    return [
      group('Models', [
        for (final e in all)
          if (e.$1.artifactKind != 'weights_only') e,
      ], 'No models yet.'),
      group('Weights', [
        for (final e in all)
          if (e.$1.artifactKind == 'weights_only') e,
      ], 'No weights files yet.'),
    ];
  }

  Future<void> _confirmDelete(BuildContext context) async {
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
            key: const ValueKey('confirm-delete-project'),
            label: 'Delete',
            primary: true,
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: T(
          'The project and its task history are removed from ML Studio. Files in the project folder are not deleted.',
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
    super.key,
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
          borderRadius: BorderRadius.circular(4),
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
          borderRadius: BorderRadius.circular(4),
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
