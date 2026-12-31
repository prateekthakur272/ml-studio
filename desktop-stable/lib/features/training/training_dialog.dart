import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show DatasetDescription;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../datasets/datasets_controller.dart';
import '../playground/playground_widgets.dart';
import '../presets/preset_bar.dart';
import '../presets/presets_controller.dart';
import 'training_controller.dart';

/// The settings of a new training run, then starts it.
class TrainingDialog extends StatefulWidget {
  const TrainingDialog({
    super.key,
    required this.project,
    required this.training,
    this.initialDatasetId,
    this.initial,
    this.presets,
  });

  /// Saved settings to fill the form from; no preset line when null.
  final PresetsController? presets;

  final Project project;
  final TrainingController training;

  /// Chosen first when it is in the project.
  final String? initialDatasetId;

  /// Settings to start from (repeating an earlier run).
  final TrainingSettings? initial;

  @override
  State<TrainingDialog> createState() => _TrainingDialogState();
}

class _TrainingDialogState extends State<TrainingDialog> {
  late final List<Dataset> _datasets = [
    for (final d
        in widget.training.datasets.datasetsOf(widget.project.id) ??
            const <Dataset>[])
      if (d.task == 'classification') d,
  ];
  Dataset? _dataset;
  DatasetDescription? _description;
  String? _problem;

  late String _name;
  late String _architecture;
  late String _epochs, _batch, _rate, _size;
  late String _optimizer, _device;
  late bool _flip, _colour, _evaluate;
  late String _weights;
  bool _nameEdited = false;

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    _dataset =
        _datasets.where((d) => d.id == widget.initialDatasetId).firstOrNull ??
        _datasets.firstOrNull;
    _architecture = s?.architecture ?? 'resnet18';
    _epochs = '${s?.epochs ?? 10}';
    _batch = '${s?.batchSize ?? 32}';
    _rate = '${s?.learningRate ?? 0.001}';
    _size = '${s?.imageSize ?? 224}';
    _optimizer = s?.optimizer ?? 'adamw';
    _device = s?.device ?? 'auto';
    _flip = s?.flip ?? true;
    _colour = s?.colour ?? false;
    _evaluate = s?.evaluateAfter ?? true;
    _weights = s?.weightsPath ?? '';
    _name = s?.name ?? '';
    _nameEdited = s != null;
    _suggestName();
    _read();
  }

  /// What is in the form, as a preset's settings; null when a number in it is not one yet.
  Map<String, Object?>? _presetConfig() {
    final problem = _check();
    if (problem != null) {
      setState(() => _problem = problem);
      return null;
    }
    return {
      if (_dataset != null) 'dataset': _dataset!.name,
      'model': _architecture,
      'epochs': int.parse(_epochs.trim()),
      'batch_size': int.parse(_batch.trim()),
      'image_size': int.parse(_size.trim()),
      'lr': double.parse(_rate.trim()),
      'optimizer': _optimizer,
      'device': _device,
      'augment': {'flip': _flip, 'color': _colour},
      if (_weights.trim().isNotEmpty) 'weights': _weights.trim(),
    };
  }

  /// Fills the form from a preset's settings; what it does not say stays as it is.
  void _applyPreset(Preset preset) {
    final c = preset.config;
    String text(String key, String current) =>
        c[key] == null ? current : '${c[key]}';
    final named = _datasets.where((d) => d.name == c['dataset']).firstOrNull;
    setState(() {
      if (named != null) _dataset = named;
      _architecture = text('model', _architecture);
      _epochs = text('epochs', _epochs);
      _batch = text('batch_size', _batch);
      _size = text('image_size', _size);
      _rate = text('lr', _rate);
      _optimizer = text('optimizer', _optimizer);
      _device = text('device', _device);
      final augment = c['augment'];
      if (augment is Map) {
        _flip = augment['flip'] == true;
        _colour = augment['color'] == true;
      }
      _weights = text('weights', _weights);
      _problem = c['dataset'] != null && named == null
          ? 'The preset’s dataset “${c['dataset']}” is not in this project: choose another.'
          : null;
    });
    if (named != null) _read();
  }

  void _suggestName() {
    if (_nameEdited || _dataset == null) return;
    final base = '${_dataset!.name}-$_architecture'.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9._-]+'),
      '-',
    );
    // Numbered, so that two runs are not called the same.
    final taken = {
      for (final run in widget.training.runsOf(widget.project.id) ?? const [])
        run.name,
    };
    _name = base;
    for (var n = 2; taken.contains(_name); n++) {
      _name = '$base-$n';
    }
  }

  Future<void> _read() async {
    final dataset = _dataset;
    if (dataset == null) return;
    setState(() {
      _description = null;
      _problem = null;
    });
    try {
      final found = await widget.training.datasets.backend.describe(
        dataset.path,
        options: optionsOf(dataset),
      );
      if (!mounted || _dataset != dataset) return;
      setState(() => _description = found);
    } on Object catch (failure) {
      if (!mounted || _dataset != dataset) return;
      setState(
        () => _problem = failure is AppError
            ? failure.message
            : 'The dataset could not be read.',
      );
    }
  }

  /// What is wrong with the numbers, or null.
  String? _check() {
    int? whole(String text, int low, int high) {
      final v = int.tryParse(text.trim());
      return v != null && v >= low && v <= high ? v : null;
    }

    if (_name.trim().isEmpty) return 'Give the run a name.';
    if (whole(_epochs, 1, 1000) == null) return 'Epochs: 1 to 1000.';
    if (whole(_batch, 1, 1024) == null) return 'Batch size: 1 to 1024.';
    if (whole(_size, 16, 1024) == null) return 'Image size: 16 to 1024.';
    final rate = double.tryParse(_rate.trim());
    if (rate == null || rate <= 0 || rate > 10) {
      return 'Learning rate: more than 0, up to 10.';
    }
    return null;
  }

  void _start() {
    final problem = _check();
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    widget.training.start(
      widget.project,
      dataset: _dataset!,
      settings: TrainingSettings(
        name: _name.trim(),
        architecture: _architecture,
        epochs: int.parse(_epochs.trim()),
        batchSize: int.parse(_batch.trim()),
        learningRate: double.parse(_rate.trim()),
        optimizer: _optimizer,
        imageSize: int.parse(_size.trim()),
        device: _device,
        flip: _flip,
        colour: _colour,
        weightsPath: _weights.trim().isEmpty ? null : _weights.trim(),
        evaluateAfter: _evaluate,
      ),
    );
    Navigator.pop(context);
  }

  Widget _choice<V>(
    String label,
    V value,
    List<(V, String)> items,
    void Function(V) set, {
    String? hint,
    Key? key,
  }) => Labeled(
    label,
    hint: hint,
    DropdownField<V>(
      key: key,
      value: value,
      items: items,
      onChanged: (v) => setState(() => set(v)),
    ),
  );

  Widget _number(
    String label,
    String value,
    void Function(String) set,
    Key key,
  ) => Expanded(
    child: Labeled(label, LineField(key: key, value: value, onChanged: set)),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final description = _description;
    final ready = _dataset != null && description != null;
    final hasSplit =
        description?.splits.containsKey('val') == true ||
        _dataset?.splitJson != null;
    return ModalScaffold(
      title: 'New training run',
      width: 640,
      onClose: () => Navigator.pop(context),
      actions: [
        Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
        Btn(
          key: const ValueKey('train-start'),
          label: 'Start training',
          primary: true,
          onClick: ready && widget.training.backend.ready ? _start : null,
        ),
      ],
      child: _datasets.isEmpty
          ? const T(
              'Add a classification dataset to this project first: a folder '
              'with one sub-folder of images per class, or a CSV with an '
              'image path and a label.',
              size: 12.5,
              maxLines: 4,
            )
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.presets case final presets?)
                    PresetBar(
                      controller: presets,
                      projectId: widget.project.id,
                      kind: 'train',
                      onApply: _applyPreset,
                      currentConfig: _presetConfig,
                    ),
                  _choice<Dataset>(
                    'Dataset',
                    _dataset!,
                    [for (final d in _datasets) (d, d.name)],
                    (v) {
                      _dataset = v;
                      _suggestName();
                      _read();
                    },
                  ),
                  if (ready && !hasSplit)
                    const NoteBox(
                      'This dataset has no train/validation split. 80% / 10% / '
                      '10% will be used, chosen by file name. Set a split on '
                      'the dataset to choose your own.',
                      kind: NoteKind.info,
                    ),
                  Labeled(
                    'Name of the new model',
                    LineField(
                      key: const ValueKey('train-name'),
                      value: _name,
                      onChanged: (v) {
                        _name = v;
                        _nameEdited = true;
                      },
                    ),
                    hint: 'Saved to the project as <name>.onnx.',
                  ),
                  _choice<String>(
                    'Model',
                    _architecture,
                    [
                      for (final (id, text) in trainingArchitectures)
                        (id, text),
                    ],
                    (v) {
                      _architecture = v;
                      _suggestName();
                    },
                    key: const ValueKey('train-architecture'),
                    hint:
                        'Starts from random weights unless you choose a '
                        'weights file below. Nothing is downloaded.',
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _number(
                        'Epochs',
                        _epochs,
                        (v) => _epochs = v,
                        const ValueKey('train-epochs'),
                      ),
                      const SizedBox(width: 10),
                      _number(
                        'Batch size',
                        _batch,
                        (v) => _batch = v,
                        const ValueKey('train-batch'),
                      ),
                      const SizedBox(width: 10),
                      _number(
                        'Learning rate',
                        _rate,
                        (v) => _rate = v,
                        const ValueKey('train-rate'),
                      ),
                      const SizedBox(width: 10),
                      _number(
                        'Image size',
                        _size,
                        (v) => _size = v,
                        const ValueKey('train-size'),
                      ),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _choice<String>('Optimizer', _optimizer, const [
                          ('adamw', 'AdamW'),
                          ('adam', 'Adam'),
                          ('sgd', 'SGD with momentum'),
                        ], (v) => _optimizer = v),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _choice<String>('Device', _device, const [
                          ('auto', 'Automatic'),
                          ('cpu', 'CPU'),
                          ('mps', 'Apple GPU'),
                          ('cuda', 'NVIDIA GPU'),
                        ], (v) => _device = v),
                      ),
                    ],
                  ),
                  CheckRow(
                    label: 'Flip images left to right while training',
                    value: _flip,
                    onChanged: (v) => setState(() => _flip = v),
                  ),
                  CheckRow(
                    label: 'Vary brightness and contrast while training',
                    value: _colour,
                    onChanged: (v) => setState(() => _colour = v),
                  ),
                  Labeled(
                    'Start from weights (optional)',
                    Row(
                      children: [
                        Expanded(
                          child: LineField(
                            key: const ValueKey('train-weights'),
                            value: _weights,
                            hint: 'A .pt or .pth file of plain weights',
                            onChanged: (v) => _weights = v,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Btn(
                          label: 'Browse…',
                          outlined: true,
                          onClick: () async {
                            final file = await openFile(
                              acceptedTypeGroups: const [
                                XTypeGroup(
                                  label: 'Weights',
                                  extensions: ['pt', 'pth'],
                                ),
                              ],
                            );
                            if (file != null && mounted) {
                              setState(() => _weights = file.path);
                            }
                          },
                        ),
                      ],
                    ),
                    hint:
                        'Only the numbers are read, so nothing in the file '
                        'runs. Layers that do not fit, such as the final one, '
                        'are left as they are.',
                  ),
                  CheckRow(
                    label:
                        'Score the new model on the validation split when '
                        'training ends',
                    value: _evaluate,
                    onChanged: (v) => setState(() => _evaluate = v),
                  ),
                  if (_problem case final problem?)
                    NoteBox(problem, kind: NoteKind.warning),
                  if (!ready && _problem == null)
                    T('Reading the dataset…', size: 12, color: p.muted),
                ],
              ),
            ),
    );
  }
}
