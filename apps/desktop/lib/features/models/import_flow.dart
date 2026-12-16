import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'inspector_widgets.dart';
import 'model_formats.dart';
import 'model_list.dart';
import 'models_controller.dart';

typedef ImportChoice = ({bool copy, ArtifactInspection inspection});

/// Picks a file, shows what it is (or why it cannot be imported), then links
/// or copies it when the user confirms.
Future<void> runImportFlow(
  BuildContext context, {
  required Project project,
  required ModelsController models,
  required ModelFilePicker pickModelFile,
}) async {
  final path = await pickModelFile();
  if (path == null || !context.mounted) return;
  final choice = await showDialog<ImportChoice>(
    context: context,
    builder: (context) => ImportDialog(models: models, path: path),
  );
  if (choice == null) return;
  await models.import(
    project,
    path,
    copy: choice.copy,
    inspection: choice.inspection,
  );
}

class ImportDialog extends StatefulWidget {
  const ImportDialog({super.key, required this.models, required this.path});

  final ModelsController models;
  final String path;

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  ArtifactInspection? _found;
  AppError? _error;
  late final Refusal? _refusal = refusalFor(widget.path);

  /// Weights-only files: the tensor count arrives after the inspection.
  int? _tensors;
  bool _counting = false;

  @override
  void initState() {
    super.initState();
    // A refused kind is never handed to the worker.
    if (_refusal == null) _inspect();
  }

  Future<void> _inspect() async {
    try {
      final found = await widget.models.inspect(widget.path);
      if (!mounted) return;
      setState(() {
        _found = found;
        _counting = found.artifactKind == 'weights_only';
      });
      if (_counting) {
        final count = await widget.models.countTensors(widget.path);
        if (!mounted) return;
        setState(() {
          _tensors = count;
          _counting = false;
        });
      }
    } on AppError catch (failure) {
      if (mounted) setState(() => _error = failure);
    } catch (failure) {
      if (!mounted) return;
      setState(
        () => _error = AppError(
          ErrorCode.internalError,
          'The file could not be inspected.',
          component: 'models',
          details: '${failure.runtimeType}',
        ),
      );
    }
  }

  void _close() => Navigator.pop(context);

  void _confirm(bool copy) =>
      Navigator.pop<ImportChoice>(context, (copy: copy, inspection: _found!));

  @override
  Widget build(BuildContext context) {
    final name = p.basename(widget.path);
    final refused = _refusal != null || _error != null;
    final found = _found;
    return ModalScaffold(
      title: refused ? 'Cannot import $name' : 'Import $name',
      width: 580,
      onClose: _close,
      actions: [
        Btn(label: refused ? 'Close' : 'Cancel', onClick: _close),
        if (!refused && found != null) ...[
          Btn(
            label: 'Copy into project',
            outlined: true,
            onClick: () => _confirm(true),
          ),
          Btn(
            label: 'Link to file',
            primary: true,
            onClick: () => _confirm(false),
          ),
        ],
      ],
      child: refused
          ? _refused(context)
          : found == null
          ? _checking(context)
          : _detected(context, found),
    );
  }

  Widget _checking(BuildContext context) => Column(
    key: const ValueKey('import-checking'),
    children: [
      const Illustration(IllustrationKind.working, size: 84),
      const SizedBox(height: 10),
      T(
        'Checking the file. Nothing in it is run.',
        size: 12.5,
        color: context.pal.muted,
      ),
    ],
  );

  Widget _refused(BuildContext context) {
    final pal = context.pal;
    final refusal = _refusal;
    final error = _error;
    final code = refusal?.code ?? error!.code;
    final title =
        refusal?.title ??
        switch (code) {
          ErrorCode.unsafeFormatRequiresConsent =>
            'Not loaded: this file asks to run code',
          ErrorCode.unsupportedFormat => 'This format is not supported',
          ErrorCode.artifactCorrupt => 'This file could not be read',
          _ => 'The file could not be imported',
        };
    final expected = formatForPath(widget.path);
    final readable = readableFormats(
      widget.models.backend.supportedFormats ?? const [],
    );
    return Column(
      key: const ValueKey('import-refused'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Illustration(
            code == ErrorCode.unsafeFormatRequiresConsent
                ? IllustrationKind.warning
                : IllustrationKind.error,
            size: 92,
          ),
        ),
        const SizedBox(height: 10),
        T(
          title,
          size: 14,
          weight: FontWeight.w700,
          align: TextAlign.center,
          maxLines: 3,
        ),
        const SizedBox(height: 8),
        T(
          refusal?.message ?? error!.message,
          size: 12.5,
          align: TextAlign.center,
          maxLines: 12,
        ),
        if (error != null &&
            expected != null &&
            readable.isNotEmpty &&
            !readable.contains(expected)) ...[
          const SizedBox(height: 8),
          T(
            'The running worker cannot read ${expected.name} files. It reads: '
            '${readable.map((f) => f.name).join(', ')}.',
            size: 12,
            color: pal.muted,
            align: TextAlign.center,
            maxLines: 4,
          ),
        ],
        const SizedBox(height: 10),
        T(
          '$neverRunsCode There is no "load anyway" option in this version.',
          size: 12,
          color: pal.muted,
          align: TextAlign.center,
          maxLines: 3,
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          MonoText(
            '${error.code.wireName} · ref ${error.diagnosticId}',
            size: 10.5,
            color: pal.muted,
            maxLines: 2,
            softWrap: true,
          ),
        ],
      ],
    );
  }

  Widget _detected(BuildContext context, ArtifactInspection found) {
    final pal = context.pal;
    final weightsOnly = found.artifactKind == 'weights_only';
    final expected = formatForPath(widget.path);
    final count = weightsOnly
        ? _counting
              ? 'counting tensors…'
              : _tensors == null
              ? 'tensor count unknown'
              : '${formatCount(_tensors!)} tensors'
        : '${formatCount(found.nodeCount)} nodes';
    return Column(
      key: const ValueKey('import-detected'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            StatusPill(label: formatName(found.format), color: pal.accent),
            StatusPill(
              label: kindLabel(found.artifactKind),
              color: weightsOnly ? pal.warn : pal.accent,
            ),
            StatusPill(label: count, color: pal.muted),
            StatusPill(label: formatBytes(found.sizeBytes), color: pal.muted),
            StatusPill(
              label: '${found.supportLevel} support',
              color: supportColor(pal, found.supportLevel),
            ),
          ],
        ),
        if (expected != null && expected.id != found.format) ...[
          const SizedBox(height: 8),
          T(
            'The file name suggests ${expected.name}, but the content is '
            '${formatName(found.format)}.',
            size: 12,
            color: pal.warn,
            maxLines: 3,
          ),
        ],
        if (weightsOnly) ...[
          const SizedBox(height: 10),
          const T(
            "This file holds weights, not the model's structure. You can "
            'inspect its tensors, but there is no graph to view or run.',
            size: 12.5,
            maxLines: 4,
          ),
        ],
        if (found.warnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final warning in found.warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 14, color: pal.warn),
                  const SizedBox(width: 6),
                  Expanded(child: T(warning, size: 12, maxLines: 8)),
                ],
              ),
            ),
        ],
        const SizedBox(height: 10),
        T(
          'Link to the file where it is, or copy it into the project folder. '
          'The original is not modified either way.',
          size: 12,
          color: pal.muted,
          maxLines: 4,
        ),
      ],
    );
  }
}
