import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'models_controller.dart';

/// Returns a model file chosen by the user, or null if dismissed.
typedef ModelFilePicker = Future<String?> Function();

/// The models section of a project page, styled in DevSpace's card language.
class ModelList extends StatefulWidget {
  const ModelList({
    super.key,
    required this.project,
    required this.models,
    required this.pickModelFile,
    required this.onOpen,
    required this.onRemoved,
  });

  final Project project;
  final ModelsController models;
  final ModelFilePicker pickModelFile;
  final ValueChanged<Artifact> onOpen;
  final ValueChanged<String> onRemoved;

  @override
  State<ModelList> createState() => _ModelListState();
}

class _ModelListState extends State<ModelList> {
  ModelsController get _models => widget.models;

  @override
  void initState() {
    super.initState();
    // After the frame: loading notifies listeners.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _models.load(widget.project.id),
    );
  }

  Future<void> _import() async {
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
    await _models.import(widget.project, path, copy: copy);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final entries = _models.modelsOf(widget.project.id);
    final importing = _models.importing.contains(widget.project.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const T('Models', size: 15, weight: FontWeight.w600),
                if (entries != null) ...[
                  const SizedBox(width: 8),
                  CountBadge(count: entries.length),
                ],
              ],
            ),
            Btn(
              icon: Icons.file_open_outlined,
              label: 'Import ONNX model',
              primary: true,
              onClick: _models.canImport && !importing ? _import : null,
            ),
          ],
        ),
        if (!_models.canImport)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: T(
              'Importing needs a running worker with ONNX support.',
              size: 12,
              color: pal.muted,
            ),
          ),
        if (importing)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: pal.border,
                color: pal.accent,
              ),
            ),
          ),
        if (_models.error case final error?)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: pal.err.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pal.err.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 15, color: pal.err),
                const SizedBox(width: 8),
                Expanded(
                  child: T(
                    '${error.message} (ref ${error.diagnosticId})',
                    size: 12.5,
                    color: pal.text,
                  ),
                ),
                Btn(
                  label: 'Dismiss',
                  height: 26,
                  outlined: true,
                  onClick: _models.clearError,
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (entries != null && entries.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.border, width: 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: pal.hover,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.account_tree_outlined,
                    size: 18,
                    color: pal.muted,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: T(
                    'No models yet. Import an .onnx file to inspect it.',
                    size: 13,
                    color: pal.muted,
                    maxLines: 2,
                  ),
                ),
              ],
            ),
          ),
        for (final (artifact, model) in entries ?? const <ModelEntry>[])
          _ModelCard(
            artifact: artifact,
            model: model,
            onOpen: () => widget.onOpen(artifact),
            onRemove: () => _confirmRemove(artifact),
          ),
      ],
    );
  }

  Future<void> _confirmRemove(Artifact artifact) async {
    final pal = context.pal;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Remove ${artifact.displayName}?',
        width: 420,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Keep', onClick: () => Navigator.pop(context, false)),
          Btn(
            label: 'Remove',
            primary: true,
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: T(
          'Only the reference is removed. No file is deleted.',
          size: 12.5,
          color: pal.muted,
          maxLines: 3,
        ),
      ),
    );
    if (confirmed ?? false) {
      if (await _models.remove(widget.project.id, artifact.id)) {
        widget.onRemoved(artifact.id);
      }
    }
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.artifact,
    required this.model,
    required this.onOpen,
    required this.onRemove,
  });

  final Artifact artifact;
  final ModelRecord model;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final missing = artifact.availabilityStatus == 'missing';
    final supportColor = switch (model.supportLevel) {
      'full' => pal.ok,
      'partial' => pal.warn,
      _ => pal.err,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HoverBuilder(
        cursor: missing ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onTap: missing ? null : onOpen,
        builder: (context, hovered) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hovered && !missing
                  ? pal.accent.withValues(alpha: 0.6)
                  : pal.border,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: (missing ? pal.err : pal.accent).withValues(
                    alpha: 0.14,
                  ),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(
                  missing ? Icons.link_off_rounded : Icons.account_tree_rounded,
                  size: 17,
                  color: missing ? pal.err : pal.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      artifact.displayName,
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: pal.text,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (missing)
                          StatusPill(label: 'File not found', color: pal.err),
                        StatusPill(
                          label: artifact.artifactKind == 'complete'
                              ? 'graph and weights'
                              : 'graph only',
                          color: pal.accent,
                        ),
                        StatusPill(
                          label: '${model.nodeCount} nodes',
                          color: pal.muted,
                        ),
                        StatusPill(
                          label: formatBytes(artifact.sizeBytes),
                          color: pal.muted,
                        ),
                        StatusPill(
                          label: '${model.supportLevel} support',
                          color: supportColor,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconBtn(
                tooltip: 'Remove from project',
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 14,
                onClick: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  var value = bytes / 1024;
  for (final unit in ['KiB', 'MiB']) {
    if (value < 1024) return '${value.toStringAsFixed(1)} $unit';
    value /= 1024;
  }
  return '${value.toStringAsFixed(1)} GiB';
}
