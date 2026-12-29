import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show WorkerState;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/illustrations.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'import_flow.dart';
import 'model_formats.dart';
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
    this.onPlayground,
    this.onEvaluate,
  });

  final Project project;
  final ModelsController models;
  final ModelFilePicker pickModelFile;
  final ValueChanged<Artifact> onOpen;
  final ValueChanged<String> onRemoved;

  /// Opens the model in the playground; the button is hidden when null.
  final ValueChanged<Artifact>? onPlayground;

  /// Starts an evaluation of the model; the button is hidden when null.
  final ValueChanged<Artifact>? onEvaluate;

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

  Future<void> _import() => runImportFlow(
    context,
    project: widget.project,
    models: _models,
    pickModelFile: widget.pickModelFile,
  );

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
              label: 'Import model',
              primary: true,
              onClick: _models.canImport && !importing ? _import : null,
            ),
          ],
        ),
        if (!_models.canImport)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: StreamBuilder<WorkerState>(
              stream: _models.worker.changes,
              initialData: _models.worker.state,
              builder: (context, snapshot) {
                final starting = snapshot.data == WorkerState.starting;
                return Row(
                  children: [
                    Flexible(
                      child: T(
                        starting ? 'Starting the Python worker…' : 'Importing needs the Python worker, which is not running.',
                        size: 12,
                        color: pal.muted,
                        maxLines: 2,
                      ),
                    ),
                    if (!starting) ...[
                      const SizedBox(width: 10),
                      Btn(
                        key: const ValueKey('start-worker'),
                        label: 'Start worker',
                        icon: Icons.play_arrow_rounded,
                        height: 26,
                        outlined: true,
                        onClick: () => _models.worker.start(),
                      ),
                    ],
                  ],
                );
              },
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
                const Illustration(IllustrationKind.empty, size: 72),
                const SizedBox(width: 14),
                Expanded(
                  child: T(
                    'No models yet. Import an ONNX, SafeTensors, PyTorch, '
                    'TensorFlow Lite, GGUF or NumPy file to inspect it.',
                    size: 13,
                    color: pal.muted,
                    maxLines: 3,
                  ),
                ),
              ],
            ),
          ),
        for (final (artifact, model) in entries ?? const <ModelEntry>[])
          _ModelCard(
            artifact: artifact,
            model: model,
            playgroundReason: _models.playgroundBlocked(artifact),
            onOpen: () => widget.onOpen(artifact),
            onPlayground: widget.onPlayground == null
                ? null
                : () => widget.onPlayground!(artifact),
            onEvaluate: widget.onEvaluate == null
                ? null
                : () => widget.onEvaluate!(artifact),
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
    this.onPlayground,
    this.onEvaluate,
    this.playgroundReason,
  });

  final Artifact artifact;
  final ModelRecord model;
  final VoidCallback onOpen;
  final VoidCallback? onPlayground;
  final VoidCallback? onEvaluate;
  final VoidCallback onRemove;
  final String? playgroundReason;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final missing = artifact.availabilityStatus == 'missing';
    final supportColor = switch (model.supportLevel) {
      'full' => pal.ok,
      'partial' => pal.warn,
      _ => pal.err,
    };

    final actions = <Widget>[
      if (!missing) ...[
        if (onPlayground != null)
          Tooltip(
            message: playgroundReason ?? 'Try the model on your own input',
            child: Btn(
              key: playgroundReason == null
                  ? const ValueKey('model-playground')
                  : const ValueKey('playground-blocked'),
              label: 'Playground',
              icon: Icons.play_arrow_rounded,
              height: 26,
              outlined: true,
              onClick: playgroundReason == null ? onPlayground : null,
            ),
          ),
        if (onEvaluate != null) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: playgroundReason ?? 'Score the model on a dataset',
            child: Btn(
              key: const ValueKey('model-evaluate'),
              label: 'Evaluate',
              icon: Icons.bar_chart_rounded,
              height: 26,
              outlined: true,
              onClick: playgroundReason == null ? onEvaluate : null,
            ),
          ),
        ],
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LayoutBuilder(
        builder: (context, size) {
          // Under the words when the card is too narrow to hold them beside.
          final narrow = size.maxWidth < 700;
          return HoverBuilder(
            cursor: missing
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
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
                      missing
                          ? Icons.link_off_rounded
                          : artifact.artifactKind == 'weights_only'
                          ? Icons.data_array_rounded
                          : Icons.account_tree_rounded,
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
                              StatusPill(
                                label: 'File not found',
                                color: pal.err,
                              ),
                            StatusPill(
                              label: formatName(artifact.format),
                              color: pal.accent,
                            ),
                            StatusPill(
                              label: kindLabel(artifact.artifactKind),
                              color: artifact.artifactKind == 'weights_only'
                                  ? pal.warn
                                  : pal.accent,
                            ),
                            if (artifact.artifactKind != 'weights_only')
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
                        if (narrow && actions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(runSpacing: 6, children: actions),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!narrow && actions.isNotEmpty) ...[
                    ...actions,
                    const SizedBox(width: 6),
                  ],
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
          );
        },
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
