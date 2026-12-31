import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../datasets/datasets_controller.dart';
import '../models/models_controller.dart';
import '../playground/playground_options.dart';
import '../playground/playground_widgets.dart';
import '../presets/preset_bar.dart';
import '../presets/presets_controller.dart';
import 'evaluations_controller.dart';

/// Chooses a model, a dataset and how to feed it, then starts a run.
class EvaluationDialog extends StatefulWidget {
  const EvaluationDialog({
    super.key,
    required this.project,
    required this.evaluations,
    this.initialModelId,
    this.initialDatasetId,
    this.presets,
  });

  /// Saved settings to fill the form from; no preset line when null.
  final PresetsController? presets;

  /// Chosen first when it is in the project.
  final String? initialModelId;
  final String? initialDatasetId;

  final Project project;
  final EvaluationsController evaluations;

  @override
  State<EvaluationDialog> createState() => _EvaluationDialogState();
}

class _EvaluationDialogState extends State<EvaluationDialog> {
  late final List<Artifact> _models = [
    for (final (artifact, _)
        in widget.evaluations.models.modelsOf(widget.project.id) ??
            const <ModelEntry>[])
      if (artifact.format == 'onnx') artifact,
  ];
  late final List<Dataset> _datasets =
      widget.evaluations.datasets.datasetsOf(widget.project.id) ?? const [];

  Artifact? _model;
  Dataset? _dataset;
  ModelSignature? _signature;
  DatasetDescription? _description;
  String? _problem;
  String _split = '';
  final _options = ImageOptions();
  String _overlap = '0.45';

  /// Dataset class for each model class, when they differ.
  List<int?>? _mapping;
  int _generation = 0;

  /// The model whose preprocessing the form was last started from.
  String? _startedFor;

  /// A split a preset asked for, applied once the dataset has been read (reading chooses a split of its own).
  String? _presetSplit;

  /// What a preset asked for that this project does not have. Kept apart from `_problem`, which reading the data clears.
  String? _presetNote;

  @override
  void initState() {
    super.initState();
    _model =
        _models.where((m) => m.id == widget.initialModelId).firstOrNull ??
        _models.firstOrNull;
    _dataset =
        _datasets.where((d) => d.id == widget.initialDatasetId).firstOrNull ??
        _datasets.firstOrNull;
    _read();
  }

  Future<void> _read() async {
    final model = _model, dataset = _dataset;
    if (model == null || dataset == null) return;
    final generation = ++_generation;
    setState(() {
      _signature = null;
      _description = null;
      _problem = null;
      _mapping = null;
    });
    try {
      final signature = await widget.evaluations.backend.describe(
        Uri.parse(model.uri).toFilePath(),
      );
      final description = await widget.evaluations.datasets.backend.describe(
        dataset.path,
        options: optionsOf(dataset),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _signature = signature;
        _description = description;
        // Once for each model, so another dataset keeps what was chosen.
        if (_startedFor != model.id) {
          _startedFor = model.id;
          _options.startFrom(signature);
        }
        _split =
            _presetSplit != null &&
                (_presetSplit!.isEmpty ||
                    description.splits.containsKey(_presetSplit))
            ? _presetSplit!
            : (description.splits.containsKey('val') ? 'val' : '');
        _presetSplit = null;
        _mapping = _byName(signature.classNames, description);
        if (signature.image == null) {
          _problem = 'This model has no image input, so it cannot be run here.';
        }
      });
    } on AppError catch (failure) {
      if (!mounted || generation != _generation) return;
      setState(() => _problem = failure.message);
    }
  }

  /// Why the model and the dataset look like they are for different tasks.
  static String? _mismatch(ModelSignature model, DatasetDescription data) {
    final flat =
        model.outputs.isNotEmpty &&
        model.outputs.every((o) => o.shape.length == 2);
    if (data.task == 'detection' && !model.detector && flat) {
      return 'This looks like a classifier, and the dataset is for object '
          'detection.';
    }
    if (data.task == 'classification' && model.detector) {
      return 'This model is an object detector, and the dataset is for '
          'classification.';
    }
    return null;
  }

  /// A starting mapping when the names are not simply the same list.
  static List<int?>? _byName(List<String> names, DatasetDescription d) {
    if (names.isEmpty || names.length > 100) return null;
    final lookup = {
      for (final c in d.classes) c.name.trim().toLowerCase(): c.index,
    };
    final found = [for (final n in names) lookup[n.trim().toLowerCase()]];
    final same =
        found.length == d.classes.length &&
        Iterable<int>.generate(found.length).every((i) => found[i] == i);
    return same ? null : found;
  }

  /// What is in the form, as a preset's settings.
  Map<String, Object?> _presetConfig() => {
    if (_dataset != null) 'dataset': _dataset!.name,
    if (_model != null) 'model': Uri.parse(_model!.uri).toFilePath(),
    if (_split.isNotEmpty) 'split': _split,
    'confidence':
        double.tryParse(_options.confidence.trim()) ?? defaultConfidence,
    'overlap': double.tryParse(_overlap.trim()) ?? 0.45,
  };

  /// Fills the form from a preset's settings; what it does not say stays as it is.
  void _applyPreset(Preset preset) {
    final c = preset.config;
    final dataset = _datasets.where((d) => d.name == c['dataset']).firstOrNull;
    final model = _models
        .where(
          (m) =>
              c['model'] is String &&
              Uri.parse(m.uri).toFilePath() == c['model'],
        )
        .firstOrNull;
    setState(() {
      if (dataset != null) _dataset = dataset;
      if (model != null) _model = model;
      if (c['confidence'] != null) _options.confidence = '${c['confidence']}';
      if (c['overlap'] != null) _overlap = '${c['overlap']}';
      _presetSplit = c['split'] is String ? c['split'] as String : null;
      _presetNote = [
        if (c['dataset'] != null && dataset == null)
          'The preset’s dataset “${c['dataset']}” is not in this project.',
        if (c['model'] is Map) 'The preset scores the model a training step makes: that is for workflows.',
        if (c['model'] is String && model == null)
          'The preset’s model is not in this project.',
      ].join(' ').trim();
      if (_presetNote!.isEmpty) _presetNote = null;
    });
    _read();
  }

  void _start() {
    final signature = _signature!;
    final spec = signature.image!;
    final problem = _options.validate(spec);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    final options = _options.toJson(spec, topK: 5)
      ..remove('top_k')
      ..remove('task');
    widget.evaluations.start(
      widget.project,
      dataset: _dataset!,
      model: _model!,
      split: _split,
      options: options,
      mapping: _mapping,
      confidence:
          double.tryParse(_options.confidence.trim()) ?? defaultConfidence,
      overlap: double.tryParse(_overlap.trim()) ?? 0.45,
    );
    Navigator.pop(context);
  }

  Widget _choice<V>(
    String label,
    V value,
    List<(V, String)> items,
    void Function(V) set,
  ) => Labeled(
    label,
    DropdownField<V>(
      value: value,
      items: items,
      onChanged: (v) => setState(() => set(v)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final signature = _signature, description = _description;
    final spec = signature?.image;
    final ready = spec != null && description != null;
    return ModalScaffold(
      title: 'New evaluation',
      width: 620,
      onClose: () => Navigator.pop(context),
      actions: [
        Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
        Btn(label: 'Run', primary: true, onClick: ready ? _start : null),
      ],
      child: _models.isEmpty || _datasets.isEmpty
          ? const T(
              'Add an ONNX model and a dataset to this project first.',
              size: 12.5,
              maxLines: 3,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.presets case final presets?)
                  PresetBar(
                    controller: presets,
                    projectId: widget.project.id,
                    kind: 'evaluate',
                    onApply: _applyPreset,
                    currentConfig: _presetConfig,
                  ),
                _choice<Artifact>(
                  'Model (ONNX)',
                  _model!,
                  [for (final m in _models) (m, m.displayName)],
                  (v) {
                    _model = v;
                    _presetNote = null;
                    _read();
                  },
                ),
                _choice<Dataset>(
                  'Dataset',
                  _dataset!,
                  [for (final d in _datasets) (d, d.name)],
                  (v) {
                    _dataset = v;
                    _presetNote = null;
                    _read();
                  },
                ),
                if (_presetNote case final note?)
                  NoteBox(note, kind: NoteKind.warning),
                if (_problem case final problem?)
                  NoteBox(problem, kind: NoteKind.warning),
                if (!ready && _problem == null)
                  T('Reading…', size: 12, color: p.muted),
                if (ready) ...[
                  if (_mismatch(signature!, description) case final note?)
                    NoteBox(note, kind: NoteKind.warning),
                  _choice<String>('Split', _split, [
                    ('', 'All samples'),
                    for (final e in description.splits.entries)
                      (e.key, '${e.key} (${e.value})'),
                  ], (v) => _split = v),
                  _choice<ResizeMode>('Resize', _options.resize, [
                    for (final m in ResizeMode.values) (m, m.label),
                  ], (v) => _options.resize = v),
                  _choice<NormPreset>('Normalisation', _options.norm, [
                    for (final m in NormPreset.values) (m, m.label),
                  ], (v) => _options.norm = v),
                  if (spec.height == null || spec.width == null)
                    Row(
                      children: [
                        for (final (label, set) in [
                          ('Height', (String v) => _options.height = v),
                          ('Width', (String v) => _options.width = v),
                        ])
                          SizedBox(
                            width: 100,
                            child: Labeled(
                              label,
                              LineField(value: '', onChanged: (v) => set(v)),
                            ),
                          ),
                      ],
                    ),
                  if (description.task == 'detection') ...[
                    _choice<BoxLayout>('Output layout', _options.boxLayout, [
                      for (final l in BoxLayout.values) (l, l.label),
                    ], (v) => _options.boxLayout = v),
                    _choice<BoxFormat>('Box values', _options.boxFormat, [
                      for (final f in BoxFormat.values) (f, f.label),
                    ], (v) => _options.boxFormat = v),
                    Row(
                      children: [
                        Expanded(
                          child: Labeled(
                            'Confidence (0 to 1) for precision, recall and F1',
                            LineField(
                              key: const ValueKey('eval-confidence'),
                              width: 80,
                              value: _options.confidence,
                              onChanged: (v) => _options.confidence = v,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Labeled(
                            'NMS overlap limit (0 to 1)',
                            LineField(
                              key: const ValueKey('eval-overlap'),
                              width: 80,
                              value: _overlap,
                              onChanged: (v) => _overlap = v,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_mapping case final mapping?) ...[
                    const SizedBox(height: 8),
                    const T(
                      'Class names differ. Choose what each model class is.',
                      size: 12,
                      weight: FontWeight.w600,
                    ),
                    for (var i = 0; i < mapping.length; i++)
                      _choice<int>(signature.classNames[i], mapping[i] ?? -1, [
                        (-1, 'Ignore'),
                        for (final c in description.classes) (c.index, c.name),
                      ], (v) => mapping[i] = v == -1 ? null : v),
                  ],
                ],
              ],
            ),
    );
  }
}
