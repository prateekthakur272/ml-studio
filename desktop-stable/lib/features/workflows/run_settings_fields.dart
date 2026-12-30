import 'package:material_ui/material_ui.dart';

import '../playground/playground_widgets.dart';
import '../training/training_controller.dart' show trainingArchitectures;

/// The settings of a run, as fields: what a training or an evaluation takes. A workflow's step and a saved preset are both
/// these settings, so both edit them here. [config] is changed in place; every change goes through [onEdit] so the owner
/// can redraw.
class RunSettingsFields extends StatelessWidget {
  const RunSettingsFields({
    super.key,
    required this.idKey,
    required this.kind,
    required this.config,
    required this.datasetNames,
    required this.modelChoices,
    required this.problems,
    required this.scope,
    required this.onEdit,
    this.modelSources = const [],
    this.onUseOutputOf,
  });

  /// Makes the keys of the fields (`<idKey>/epochs`), so two of them on a screen stay apart.
  final String idKey;

  /// `train` or `evaluate`.
  final String kind;
  final Map<String, Object?> config;
  final List<String> datasetNames;

  /// Models of the project an evaluation can score: label and absolute path.
  final List<(String, String)> modelChoices;

  /// What is wrong with a field, by field, in words that begin with [scope].
  final Map<String, String> problems;

  /// Names where a problem is, such as `Step "train"` or `The preset`.
  final String scope;
  final void Function(VoidCallback change) onEdit;

  /// Training steps whose model an evaluation can score (a workflow's), by step id. Empty for a preset.
  final List<String> modelSources;

  /// Told when an evaluation is set to score a step's model, so that step is waited for.
  final void Function(String stepId)? onUseOutputOf;

  Map<String, Object?> get _augment {
    final a = config['augment'];
    return a is Map ? a.cast<String, Object?>() : {};
  }

  /// A number setting. What is not a number yet (half typed) is told, not saved.
  Widget _number(
    String key,
    String label, {
    bool whole = false,
    double? min,
    double? max,
    double fallback = 0,
  }) {
    final raw = config[key];
    return Expanded(
      child: Labeled(
        label,
        LineField(
          key: ValueKey('$idKey/$key'),
          value: raw == null
              ? '$fallback'.replaceAll(RegExp(r'\.0$'), '')
              : '$raw',
          onChanged: (text) {
            final v = whole
                ? int.tryParse(text.trim())
                : double.tryParse(text.trim());
            final bad =
                v == null ||
                (min != null && v < min) ||
                (max != null && v > max);
            onEdit(() {
              if (bad) {
                problems['$idKey/$key'] =
                    '$scope: $label must be ${whole ? 'a whole number' : 'a number'}'
                    '${min != null && max != null ? ' from ${_n(min)} to ${_n(max)}' : ''}.';
              } else {
                problems.remove('$idKey/$key');
                config[key] = v;
              }
            });
          },
        ),
      ),
    );
  }

  static String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  Widget _choice(
    String key,
    String label,
    String fallback,
    List<(String, String)> items,
  ) {
    final value = '${config[key] ?? fallback}';
    return Expanded(
      child: Labeled(
        label,
        DropdownField<String>(
          key: ValueKey('$idKey/$key'),
          value: value,
          items: [
            ...items,
            if (!items.any((i) => i.$1 == value)) (value, value),
          ],
          onChanged: (v) => onEdit(() => config[key] = v),
        ),
      ),
    );
  }

  Widget _dataset() {
    final value = '${config['dataset'] ?? ''}';
    return Labeled(
      'Dataset',
      DropdownField<String>(
        key: ValueKey('$idKey/dataset'),
        value: value,
        items: [
          ('', 'Choose a dataset…'),
          for (final n in datasetNames) (n, n),
          if (value.isNotEmpty && !datasetNames.contains(value)) (value, value),
        ],
        onChanged: (v) => onEdit(() => config['dataset'] = v),
      ),
    );
  }

  /// Where an evaluation's model comes from: a model of the project, or the one a training step makes.
  Widget _model() {
    final model = config['model'];
    final from = model is Map ? '${model['from']}' : null;
    final path = model is String ? model : '';
    final trained = modelSources;
    final value = from != null ? 'from:$from' : path;
    return Labeled(
      'Model',
      DropdownField<String>(
        key: ValueKey('$idKey/model'),
        value: value,
        items: [
          ('', 'Choose a model…'),
          for (final id in trained)
            ('from:$id', 'The model made by step "$id"'),
          for (final (label, p) in modelChoices) (p, label),
          if (value.isNotEmpty &&
              !value.startsWith('from:') &&
              !modelChoices.any((m) => m.$2 == value))
            (value, value),
          if (from != null && !trained.contains(from))
            ('from:$from', 'The model made by step "$from"'),
        ],
        onChanged: (v) => onEdit(() {
          if (v.startsWith('from:')) {
            final id = v.substring(5);
            config['model'] = {'from': id};
            onUseOutputOf?.call(id);
          } else if (v.isEmpty) {
            config.remove('model');
          } else {
            config['model'] = v;
          }
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _dataset(),
      if (kind == 'train') ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _choice('model', 'Architecture', 'resnet18', [
              for (final (id, text) in trainingArchitectures)
                (id, text.split(':').first),
            ]),
            const SizedBox(width: 10),
            _choice('optimizer', 'Optimizer', 'adamw', const [
              ('adamw', 'AdamW'),
              ('adam', 'Adam'),
              ('sgd', 'SGD with momentum'),
            ]),
            const SizedBox(width: 10),
            _choice('device', 'Device', 'auto', const [
              ('auto', 'Automatic'),
              ('cpu', 'CPU'),
              ('mps', 'Apple GPU'),
              ('cuda', 'NVIDIA GPU'),
            ]),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _number(
              'epochs',
              'Epochs',
              whole: true,
              min: 1,
              max: 1000,
              fallback: 10,
            ),
            const SizedBox(width: 10),
            _number(
              'batch_size',
              'Batch size',
              whole: true,
              min: 1,
              max: 1024,
              fallback: 32,
            ),
            const SizedBox(width: 10),
            _number(
              'image_size',
              'Image size',
              whole: true,
              min: 16,
              max: 1024,
              fallback: 224,
            ),
            const SizedBox(width: 10),
            _number(
              'lr',
              'Learning rate',
              min: 0.00000001,
              max: 10,
              fallback: 0.001,
            ),
          ],
        ),
        CheckRow(
          label: 'Flip images left to right while training',
          value: _augment['flip'] == true,
          onChanged: (v) =>
              onEdit(() => config['augment'] = {..._augment, 'flip': v}),
        ),
        CheckRow(
          label: 'Vary brightness and contrast while training',
          value: _augment['color'] == true,
          onChanged: (v) =>
              onEdit(() => config['augment'] = {..._augment, 'color': v}),
        ),
        Labeled(
          'Start from weights (optional)',
          LineField(
            key: ValueKey('$idKey/weights'),
            value: '${config['weights'] ?? ''}',
            hint: 'A weights file, as a full path',
            onChanged: (v) => onEdit(() {
              if (v.trim().isEmpty) {
                config.remove('weights');
              } else {
                config['weights'] = v.trim();
              }
            }),
          ),
        ),
      ] else ...[
        _model(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _number('confidence', 'Confidence', min: 0, max: 1, fallback: 0.25),
            const SizedBox(width: 10),
            _number('overlap', 'Overlap', min: 0, max: 1, fallback: 0.45),
            const SizedBox(width: 10),
            _choice('split', 'Part of the dataset', '', const [
              ('', 'All of it'),
              ('train', 'Training part'),
              ('val', 'Validation part'),
              ('test', 'Test part'),
            ]),
          ],
        ),
      ],
    ],
  );
}
