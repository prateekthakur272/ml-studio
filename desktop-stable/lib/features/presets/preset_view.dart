import 'package:material_ui/material_ui.dart';

import '../../components/card.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import '../workflows/run_settings_fields.dart';
import 'presets_controller.dart';

/// One preset as a panel: its settings as the same fields a run or a workflow step has. The file is never opened.
class PresetView extends StatefulWidget {
  const PresetView({
    super.key,
    required this.controller,
    required this.projectId,
    required this.kind,
    required this.name,
    this.datasetNames = const [],
    this.modelChoices = const [],
    this.onRenamed,
    this.onDeleted,
  });

  final PresetsController controller;
  final String projectId;
  final String kind;
  final String name;
  final List<String> datasetNames;
  final List<(String, String)> modelChoices;
  final ValueChanged<Preset>? onRenamed;
  final VoidCallback? onDeleted;

  @override
  State<PresetView> createState() => _PresetViewState();
}

class _PresetViewState extends State<PresetView> {
  Preset? _draft;
  Preset? _baseline;
  String _name = '';
  final _problems = <String, String>{};
  String? _hostProblem;
  bool _saving = false;

  PresetsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_saved);
    _saved();
  }

  @override
  void dispose() {
    _c.removeListener(_saved);
    super.dispose();
  }

  bool _same(Preset a, Preset b) =>
      a.description == b.description &&
      '${a.config}' == '${b.config}' &&
      a.name == b.name;

  void _saved() {
    final saved = _c.preset(widget.projectId, widget.kind, widget.name);
    if (saved == null) {
      if (mounted) setState(() {});
      return;
    }
    final base = _baseline;
    if (base == null || !_same(saved, base)) {
      final untouched =
          _draft == null || (base != null && _same(_draft!, base));
      _baseline = saved.copy();
      if (untouched) {
        _draft = saved.copy();
        _name = saved.name;
      }
      _problems.clear();
      if (mounted) setState(() {});
    }
  }

  bool _differs() =>
      _draft!.description != _baseline!.description ||
      '${_draft!.config}' != '${_baseline!.config}';

  bool get _changed =>
      _draft != null &&
      _baseline != null &&
      (_name != _baseline!.name || _differs());

  bool get _nameOk =>
      RegExp(r'^[A-Za-z0-9_\- ]{1,60}$').hasMatch(_name) &&
      _name == _name.trim();

  void _edit(VoidCallback change) => setState(() {
    change();
    _hostProblem = null;
  });

  Future<void> _save() async {
    final draft = _draft!;
    setState(() {
      _saving = true;
      _hostProblem = null;
    });
    final replacing = _baseline!.name;
    final next = Preset(
      kind: draft.kind,
      name: _name,
      description: draft.description,
      config: draft.config,
    );
    final message = await _c.save(widget.projectId, next, replacing: replacing);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _hostProblem = message;
    });
    if (message == null && _name != replacing) widget.onRenamed?.call(next);
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => ModalScaffold(
        title: 'Delete preset',
        width: 420,
        onClose: () => Navigator.pop(context, false),
        actions: [
          Btn(label: 'Cancel', onClick: () => Navigator.pop(context, false)),
          Btn(
            key: const ValueKey('preset-delete-confirm'),
            label: 'Delete',
            danger: true,
            onClick: () => Navigator.pop(context, true),
          ),
        ],
        child: T(
          'Delete “${widget.name}”? Runs and workflows that were made from it keep their own settings.',
          size: 12.5,
          maxLines: 4,
        ),
      ),
    );
    if (sure != true) return;
    final message = await _c.remove(widget.projectId, _baseline!);
    if (!mounted) return;
    if (message == null) {
      widget.onDeleted?.call();
    } else {
      setState(() => _hostProblem = message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final p = context.pal;
      final draft = _draft;
      if (draft == null) {
        return Center(
          child: T(
            _c.isLoaded(widget.projectId)
                ? 'This preset is not in the project any more.'
                : 'Reading the project’s presets…',
            size: 13,
            color: p.muted,
          ),
        );
      }
      final editable = draft.kind == 'train' || draft.kind == 'evaluate';
      final problems = [
        if (!_nameOk) 'The name is 1 to 60 letters, digits, spaces, - or _.',
        ..._problems.values,
      ];
      return Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 18, color: p.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: T(
                        widget.name,
                        size: 16,
                        weight: FontWeight.w700,
                        maxLines: 1,
                      ),
                    ),
                    Flexible(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.end,
                        children: [
                          Btn(
                            key: const ValueKey('preset-save'),
                            label: _saving ? 'Saving…' : 'Save',
                            icon: Icons.save_outlined,
                            primary: true,
                            onClick: problems.isEmpty && _changed && !_saving
                                ? _save
                                : null,
                          ),
                          Btn(
                            key: const ValueKey('preset-delete'),
                            label: 'Delete',
                            icon: Icons.delete_outline_rounded,
                            outlined: true,
                            onClick: _delete,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Labeled(
                        'Name',
                        LineField(
                          key: const ValueKey('preset-name'),
                          value: _name,
                          onChanged: (v) => _edit(() => _name = v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 160,
                      child: Labeled(
                        'For',
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: StatusPill(
                            label:
                                [
                                  for (final (k, l) in presetKinds)
                                    if (k == draft.kind) l,
                                ].firstOrNull ??
                                draft.kind,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Labeled(
                  'Description',
                  LineField(
                    key: const ValueKey('preset-description'),
                    value: draft.description,
                    hint: 'What it is for',
                    onChanged: (v) => _edit(() => draft.description = v),
                  ),
                ),
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: editable
                      ? RunSettingsFields(
                          idKey: 'preset',
                          kind: draft.kind,
                          config: draft.config,
                          datasetNames: widget.datasetNames,
                          modelChoices: widget.modelChoices,
                          problems: _problems,
                          scope: 'The preset',
                          onEdit: _edit,
                        )
                      : _readOnly(p, draft),
                ),
                const SizedBox(height: 12),
                for (final message in problems)
                  NoteBox(message, kind: NoteKind.warning),
                if (_hostProblem != null)
                  NoteBox(_hostProblem!, kind: NoteKind.error),
              ],
            ),
          ),
        ),
      );
    },
  );

  /// A kind with no form yet: its settings, listed.
  Widget _readOnly(Pal p, Preset draft) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      T(
        'This kind of preset has no form yet. Its settings are listed here as they are saved.',
        size: 12,
        color: p.muted,
        maxLines: 3,
      ),
      const SizedBox(height: 8),
      for (final e in draft.config.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            children: [
              SizedBox(width: 140, child: T(e.key, size: 12, color: p.muted)),
              Expanded(child: MonoText('${e.value}', size: 12)),
            ],
          ),
        ),
    ],
  );
}
