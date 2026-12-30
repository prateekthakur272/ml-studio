import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as path;

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../core/persistence/project_folder.dart';
import '../../core/persistence/file_repositories.dart';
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
        HostProjectRepository.sanitizeSubfolderName(raw),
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

/// How many of each thing a project holds.
class ProjectSummary {
  const ProjectSummary({
    required this.models,
    required this.datasets,
    required this.runs,
    this.training = 0,
  });

  final int models;
  final int datasets;
  final int runs;
  final int training;

  bool get allDone => models > 0 && datasets > 0 && runs > 0;
}

class ProjectView extends StatefulWidget {
  const ProjectView({
    super.key,
    required this.project,
    required this.models,
    this.summary,
    this.onImportModel,
    this.onAddDataset,
    this.onNewEvaluation,
    this.onNewTraining,
    this.onNewNotebook,
    this.onRename,
    this.onOpenPackages,
    this.onOpenSettings,
    this.onTryModel,
  });

  final Project project;
  final Widget models;

  /// What the project holds now; the header counts it and the guide follows it.
  final ProjectSummary? summary;

  /// Header actions; each is disabled when null.
  final VoidCallback? onImportModel;
  final VoidCallback? onAddDataset;
  final VoidCallback? onNewEvaluation;
  final VoidCallback? onNewTraining;
  final VoidCallback? onNewNotebook;

  /// Opens the project's package manager; no button when null.
  final VoidCallback? onOpenPackages;

  /// Opens the project editor (General, Python, Data, Sandbox, Artifacts); no button when null.
  final VoidCallback? onOpenSettings;

  /// Asks for a new name for the project; no pencil when null.
  final VoidCallback? onRename;

  /// Opens a model in the playground, for the guide's "try it" step.
  final VoidCallback? onTryModel;

  @override
  State<ProjectView> createState() => _ProjectViewState();
}

class _ProjectViewState extends State<ProjectView> {
  Project get project => widget.project;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, summary),
                if (summary != null && !summary.allDone) ...[
                  const SizedBox(height: 14),
                  _GetStarted(
                    summary: summary,
                    onImportModel: widget.onImportModel,
                    onTryModel: widget.onTryModel,
                    onAddDataset: widget.onAddDataset,
                    onNewEvaluation: widget.onNewEvaluation,
                  ),
                ],
                const SizedBox(height: 20),
                widget.models,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, ProjectSummary? summary) {
    final p = context.pal;
    final services = AppServices.of(context);
    String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: p.accent.withValues(alpha: 0.35)),
                ),
                child: Icon(Icons.folder_rounded, size: 22, color: p.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: T(
                            project.name,
                            size: 19,
                            weight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        if (widget.onRename != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: IconBtn(
                              key: const ValueKey('rename-project'),
                              tooltip: 'Rename the project',
                              icon: Icons.drive_file_rename_outline_rounded,
                              size: 24,
                              iconSize: 14,
                              onClick: widget.onRename,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: MonoText(
                            project.rootPath,
                            size: 12,
                            color: p.muted,
                            selectable: true,
                          ),
                        ),
                        IconBtn(
                          tooltip: 'Show in the file manager',
                          icon: Icons.folder_open_outlined,
                          size: 22,
                          iconSize: 13,
                          onClick: () =>
                              unawaited(services.reveal(project.rootPath)),
                        ),
                        IconBtn(
                          tooltip: 'Copy the path',
                          icon: Icons.copy_rounded,
                          size: 22,
                          iconSize: 12,
                          onClick: () =>
                              unawaited(services.copyText(project.rootPath)),
                        ),
                      ],
                    ),
                    if (ProjectFolder.readSync(project.rootPath)
                        .description
                        .isNotEmpty) ...[
                      const SizedBox(height: 4),
                      T(
                        ProjectFolder.readSync(project.rootPath).description,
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
          if (summary != null) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusPill(
                  label: count(summary.models, 'model', 'models'),
                  color: p.accent,
                ),
                StatusPill(
                  label: count(summary.datasets, 'dataset', 'datasets'),
                  color: p.accent,
                ),
                if (summary.training > 0)
                  StatusPill(
                    label: count(
                      summary.training,
                      'training run',
                      'training runs',
                    ),
                    color: p.accent,
                  ),
                StatusPill(
                  label: count(summary.runs, 'evaluation', 'evaluations'),
                  color: p.accent,
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn(
                key: const ValueKey('overview-import'),
                icon: Icons.file_open_outlined,
                label: 'Import model',
                primary: true,
                onClick: widget.onImportModel,
              ),
              Btn(
                key: const ValueKey('overview-dataset'),
                icon: Icons.dataset_outlined,
                label: 'Add dataset',
                outlined: true,
                onClick: widget.onAddDataset,
              ),
              if (widget.onOpenSettings != null)
                Btn(
                  key: const ValueKey('project-settings'),
                  icon: Icons.tune_rounded,
                  label: 'Project settings',
                  outlined: true,
                  onClick: widget.onOpenSettings,
                ),
              if (widget.onOpenPackages != null)
                Btn(
                  key: const ValueKey('overview-packages'),
                  icon: Icons.inventory_2_outlined,
                  label: 'Environment',
                  outlined: true,
                  onClick: widget.onOpenPackages,
                ),
              if (widget.onNewNotebook != null)
                Btn(
                  key: const ValueKey('overview-notebook'),
                  icon: Icons.menu_book_outlined,
                  label: 'New notebook',
                  outlined: true,
                  onClick: widget.onNewNotebook,
                ),
              if (widget.onNewTraining != null)
                Btn(
                  key: const ValueKey('overview-train'),
                  icon: Icons.model_training_rounded,
                  label: 'Train a model',
                  outlined: true,
                  onClick: widget.onNewTraining,
                ),
              Tooltip(
                message: widget.onNewEvaluation == null
                    ? 'Needs a model and a dataset'
                    : 'Score a model on a dataset',
                child: Btn(
                  key: const ValueKey('overview-evaluate'),
                  icon: Icons.bar_chart_rounded,
                  label: 'New evaluation',
                  outlined: true,
                  onClick: widget.onNewEvaluation,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The rarely changed settings, folded away, and the one dangerous action.
}

/// The first steps of a project, ticked off as they are done and gone once all
/// are. Each says what it is for and does it from here.
class _GetStarted extends StatelessWidget {
  const _GetStarted({
    required this.summary,
    required this.onImportModel,
    required this.onTryModel,
    required this.onAddDataset,
    required this.onNewEvaluation,
  });

  final ProjectSummary summary;
  final VoidCallback? onImportModel;
  final VoidCallback? onTryModel;
  final VoidCallback? onAddDataset;
  final VoidCallback? onNewEvaluation;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final steps = [
      (
        'Add a model',
        'ONNX, TensorFlow Lite, GGUF, PyTorch, SafeTensors or NumPy.',
        summary.models > 0,
        'Import model',
        onImportModel,
      ),
      (
        'Try it',
        'Run it on a picture, the camera or text in the Playground, or chat '
            'with a language model.',
        false,
        'Open the Playground',
        summary.models > 0 ? onTryModel : null,
      ),
      (
        'Add a dataset',
        'COCO, YOLO, Pascal VOC, class folders or CSV. Its files are only read.',
        summary.datasets > 0,
        'Add dataset',
        onAddDataset,
      ),
      (
        'Score the model',
        'Run it over the dataset for accuracy, mAP, confusion matrices and '
            'curves.',
        summary.runs > 0,
        'New evaluation',
        summary.models > 0 && summary.datasets > 0 ? onNewEvaluation : null,
      ),
    ];
    return Container(
      key: const ValueKey('get-started'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const T('Get started', size: 14, weight: FontWeight.w600),
          const SizedBox(height: 10),
          for (final (i, (title, detail, done, action, onTap)) in steps.indexed)
            Padding(
              padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 12),
              child: LayoutBuilder(
                builder: (context, size) {
                  // The button goes under the words when there is no room.
                  final narrow = size.maxWidth < 560;
                  final words = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T(
                        title,
                        size: 13,
                        weight: FontWeight.w600,
                        color: done ? p.muted : p.text,
                      ),
                      T(detail, size: 12, color: p.muted, maxLines: 3),
                      if (narrow && !done) ...[
                        const SizedBox(height: 6),
                        Btn(
                          label: action,
                          height: 26,
                          outlined: true,
                          onClick: onTap,
                        ),
                      ],
                    ],
                  );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 18,
                        color: done ? p.ok : p.muted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: words),
                      if (!narrow && !done) ...[
                        const SizedBox(width: 10),
                        Btn(
                          label: action,
                          height: 26,
                          outlined: true,
                          onClick: onTap,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
