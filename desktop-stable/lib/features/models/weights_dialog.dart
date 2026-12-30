import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../playground/playground_widgets.dart';
import '../training/training_controller.dart' show trainingArchitectures;
import 'models_controller.dart';

/// Makes a runnable ONNX model from a file of weights. A weights file holds numbers, not the model's structure, so the
/// structure has to be one the app knows: the person picks it, or leaves it to the app to find one the weights fit
/// exactly. Nothing in the file runs. Pops with the new file's path.
class WeightsDialog extends StatefulWidget {
  const WeightsDialog({
    super.key,
    required this.models,
    required this.projectRoot,
    required this.source,
  });

  final ModelsController models;
  final String projectRoot;
  final String source;

  @override
  State<WeightsDialog> createState() => _WeightsDialogState();
}

class _WeightsDialogState extends State<WeightsDialog> {
  String _architecture = 'auto';
  String _size = '224';
  String _names = '';
  bool _working = false;
  String? _failure;

  int? get _imageSize {
    final size = int.tryParse(_size.trim());
    return size != null && size >= 16 && size <= 4096 ? size : null;
  }

  Future<void> _make() async {
    final size = _imageSize;
    if (size == null) return;
    final names = [
      for (final n in _names.split(','))
        if (n.trim().isNotEmpty) n.trim(),
    ];
    setState(() {
      _working = true;
      _failure = null;
    });
    try {
      final output = await widget.models.weightsToOnnx(
        widget.source,
        p.join(widget.projectRoot, 'artifacts', 'models'),
        project: widget.projectRoot,
        architecture: _architecture == 'auto' ? null : _architecture,
        classNames: names.isEmpty ? null : names,
        imageSize: size,
      );
      if (mounted) Navigator.pop(context, output);
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _failure = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModalScaffold(
      title: 'Make a runnable model (ONNX)',
      width: 560,
      onClose: _working ? () {} : () => Navigator.pop(context),
      actions: [
        Btn(
          label: 'Cancel',
          onClick: _working ? null : () => Navigator.pop(context),
        ),
        Btn(
          key: const ValueKey('weights-make'),
          label: _working ? 'Working…' : 'Make the model',
          primary: true,
          onClick: _working || _imageSize == null ? null : _make,
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoText(widget.source, size: 11, selectable: true),
            const SizedBox(height: 8),
            const T(
              'A file of weights holds numbers, not the model’s structure. '
              'Choose the structure they belong to, or let the app find one '
              'they fit exactly. The weights are loaded into it and written as '
              'an ONNX model you can run in the playground and evaluate. '
              'Nothing in the file runs: only its numbers are read. The result '
              'is a new file in the project’s artifacts/models folder; the original is '
              'never changed. It needs PyTorch, torchvision and onnx in this '
              'project’s Python environment.',
              size: 12,
              maxLines: 8,
            ),
            const SizedBox(height: 10),
            Labeled(
              'Structure',
              DropdownField<String>(
                key: const ValueKey('weights-architecture'),
                value: _architecture,
                items: [
                  ('auto', 'Find one the weights fit'),
                  for (final (id, text) in trainingArchitectures) (id, text),
                ],
                onChanged: (v) => setState(() => _architecture = v),
              ),
            ),
            Labeled(
              'Picture size the model takes (pixels, width and height)',
              LineField(
                key: const ValueKey('weights-size'),
                value: _size,
                onChanged: (v) => setState(() => _size = v),
              ),
              hint: _imageSize == null
                  ? 'A whole number from 16 to 4096.'
                  : null,
            ),
            Labeled(
              'Class names, in order, separated by commas (optional)',
              LineField(
                key: const ValueKey('weights-names'),
                value: _names,
                onChanged: (v) => _names = v,
              ),
            ),
            if (_failure case final failure?)
              NoteBox(failure, kind: NoteKind.error),
          ],
        ),
      ),
    );
  }
}
