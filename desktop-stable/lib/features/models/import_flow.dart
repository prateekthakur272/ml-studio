import 'dart:async';
import 'dart:io';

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

/// [path] is the file to register: the chosen one, or its conversion.
typedef ImportChoice = ({
  String path,
  bool copy,
  ArtifactInspection inspection,
});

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
    builder: (context) => ImportDialog(
      models: models,
      path: path,
      // Where a converted model is written.
      outputDir: p.join(project.rootPath, 'artifacts'),
      project: project.rootPath,
    ),
  );
  if (choice == null) return;
  await models.import(
    project,
    choice.path,
    copy: choice.copy,
    inspection: choice.inspection,
  );
}

class ImportDialog extends StatefulWidget {
  const ImportDialog({
    super.key,
    required this.models,
    required this.path,
    this.outputDir,
    this.project,
  });

  final ModelsController models;
  final String path;

  /// Null where conversion is not offered.
  final String? outputDir;
  final String? project;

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

  /// The file being looked at; a conversion replaces the chosen one.
  late String _path = widget.path;
  _Conversion _conversion = _Conversion.none;

  /// What the conversion dialog is for: ONNX, or a load in the sandbox.
  bool _sandboxMode = false;
  String? _conversionFailure;
  final _cancel = Completer<void>();
  String _shape = '';

  bool get _converted => _path != widget.path;

  /// The runtime refused a whole model for running code, so it can be converted.
  bool get _convertible =>
      widget.outputDir != null &&
      widget.project != null &&
      _error?.code == ErrorCode.unsafeFormatRequiresConsent &&
      _error!.message.contains('full pickled model');

  /// Any file that asks to run code can be loaded in the sandbox instead, and
  /// kept as the arrays and settings it holds.
  bool get _sandboxLoadable =>
      widget.outputDir != null &&
      widget.project != null &&
      !_converted &&
      _error?.code == ErrorCode.unsafeFormatRequiresConsent;

  @override
  void dispose() {
    // Closing the dialog stops a conversion in progress.
    if (!_cancel.isCompleted) _cancel.complete();
    super.dispose();
  }

  Future<void> _convert() async {
    List<int>? shape;
    if (!_sandboxMode && _shape.trim().isNotEmpty) {
      final sizes = [for (final s in _shape.split(',')) int.tryParse(s.trim())];
      if (sizes.any((s) => s == null || s < 1)) {
        setState(
          () => _conversionFailure =
              'Write the input shape as whole numbers, such as 1,3,224,224.',
        );
        return;
      }
      shape = sizes.cast<int>();
    }
    setState(() {
      _conversion = _Conversion.running;
      _conversionFailure = null;
    });
    try {
      final output = _sandboxMode
          ? await widget.models.loadPickled(
              widget.path,
              widget.outputDir!,
              project: widget.project!,
              cancelWhen: _cancel.future,
            )
          : await widget.models.convertToOnnx(
              widget.path,
              widget.outputDir!,
              project: widget.project!,
              inputShape: shape,
              cancelWhen: _cancel.future,
            );
      if (!mounted) return;
      setState(() {
        _path = output;
        _error = null;
        _conversion = _Conversion.none;
      });
      await _inspect();
    } on AppError catch (failure) {
      if (!mounted) return;
      setState(() {
        _conversion = _Conversion.asking;
        _conversionFailure = failure.message;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // A refused kind is never handed to the worker.
    if (_refusal == null) _inspect();
  }

  Future<void> _inspect() async {
    try {
      final found = await widget.models.inspect(_path);
      if (!mounted) return;
      setState(() {
        _found = found;
        _counting = found.artifactKind == 'weights_only';
      });
      if (_counting) {
        final count = await widget.models.countTensors(_path);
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

  void _confirm(bool copy) => Navigator.pop<ImportChoice>(context, (
    path: _path,
    copy: copy,
    inspection: _found!,
  ));

  @override
  Widget build(BuildContext context) {
    final name = p.basename(_path);
    if (_conversion != _Conversion.none) return _conversionDialog(context);
    final refused = _refusal != null || _error != null;
    final found = _found;
    return ModalScaffold(
      title: refused ? 'Cannot import $name' : 'Import $name',
      width: 580,
      onClose: _close,
      actions: [
        Btn(label: refused ? 'Close' : 'Cancel', onClick: _close),
        if (_sandboxLoadable)
          Btn(
            key: const ValueKey('import-sandbox-load'),
            label: 'Load in the sandbox…',
            primary: !_convertible,
            outlined: _convertible,
            onClick: () => setState(() {
              _sandboxMode = true;
              _conversion = _Conversion.asking;
            }),
          ),
        if (_convertible)
          Btn(
            label: 'Convert to ONNX…',
            primary: true,
            onClick: () => setState(() {
              _sandboxMode = false;
              _conversion = _Conversion.asking;
            }),
          ),
        // A converted model is already in the project folder.
        if (!refused && found != null && _converted)
          Btn(
            label: 'Add to project',
            primary: true,
            onClick: () => _confirm(false),
          ),
        if (!refused && found != null && !_converted) ...[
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

  static String get _confinement => Platform.isWindows
      ? 'Windows has no sandbox for it, so the code has the same access to your '
            'computer as you do. Continue only if you trust the file.'
      : 'It runs in a sandbox with no network and no access to your files'
            '${Platform.isLinux ? ' (on Linux this needs bubblewrap)' : ''}. '
            'A sandbox is not a guarantee: continue only if you trust the file.';

  Widget _conversionDialog(BuildContext context) {
    final pal = context.pal;
    final running = _conversion == _Conversion.running;
    final failure = _conversionFailure;
    return ModalScaffold(
      title: _sandboxMode
          ? 'Load ${p.basename(widget.path)} in the sandbox'
          : 'Convert ${p.basename(widget.path)} to ONNX',
      width: 580,
      onClose: _close,
      actions: [
        Btn(label: 'Cancel', onClick: _close),
        if (!running)
          Btn(
            label: _sandboxMode
                ? 'I trust this file, load it'
                : 'I trust this file, convert',
            primary: true,
            onClick: _convert,
          ),
      ],
      child: Column(
        key: const ValueKey('import-convert'),
        children: [
          Illustration(
            running ? IllustrationKind.working : IllustrationKind.warning,
            size: 84,
          ),
          const SizedBox(height: 10),
          T(
            running
                ? (_sandboxMode
                      ? 'Loading in the sandbox. This can take a minute.'
                      : 'Converting. This can take a few minutes, longer the '
                            'first time.')
                : (_sandboxMode
                      ? 'Loading runs the code inside this file. $_confinement'
                      : 'Converting runs the code inside this file. '
                            '$_confinement'),
            size: 12.5,
            align: TextAlign.center,
            maxLines: 7,
          ),
          if (!running && !_sandboxMode) ...[
            const SizedBox(height: 10),
            T(
              "Shape of the model's input, such as 1,3,224,224. Leave it empty "
              "if the model's library can export it.",
              size: 12,
              color: pal.muted,
              align: TextAlign.center,
              maxLines: 3,
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: 240,
              child: CompactTextField(
                fieldKey: const ValueKey('convert-shape'),
                initialValue: _shape,
                onChanged: (value) => _shape = value,
              ),
            ),
          ],
          const SizedBox(height: 8),
          T(
            _sandboxMode
                ? 'The original file is not changed. What is in it is saved '
                      'as a SafeTensors file in the project’s artifacts '
                      'folder: every array, and the settings it carried '
                      '(training arguments and the like) as text. The model '
                      'cannot be run from it.'
                : 'The original file is not changed; the ONNX file is written '
                      "to the project's artifacts folder.",
            size: 12,
            color: pal.muted,
            align: TextAlign.center,
            maxLines: 4,
          ),
          if (failure != null) ...[
            const SizedBox(height: 10),
            T(
              failure,
              size: 12,
              color: pal.warn,
              align: TextAlign.center,
              maxLines: 8,
            ),
          ],
        ],
      ),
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
          _sandboxLoadable
              ? '$neverRunsCode You can load it in a sandbox instead, which '
                    'runs it once, after you confirm${_convertible ? ', or convert it to ONNX' : ''}.'
              : neverRunsCode,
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

enum _Conversion { none, asking, running }
