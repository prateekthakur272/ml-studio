import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/rename_dialog.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'presets_controller.dart';

/// The line at the top of a run's form that fills it from a saved preset, and saves what is in it as one.
class PresetBar extends StatefulWidget {
  const PresetBar({
    super.key,
    required this.controller,
    required this.projectId,
    required this.kind,
    required this.onApply,
    required this.currentConfig,
    this.refusal,
    this.idKey = '',
  });

  /// Told apart in a screen that has several bars (one per workflow step): the keys end with it.
  final String idKey;

  final PresetsController controller;
  final String projectId;

  /// `train` or `evaluate`: only presets of this kind are offered.
  final String kind;

  /// Fill the form from this preset's settings.
  final void Function(Preset preset) onApply;

  /// What is in the form now, as a preset's settings; null when the form cannot say yet (it has a problem).
  final Map<String, Object?>? Function() currentConfig;

  /// Why what is in the form cannot be saved as a preset, or null when it can. Said in the bar.
  final String? Function()? refusal;

  @override
  State<PresetBar> createState() => _PresetBarState();
}

class _PresetBarState extends State<PresetBar> {
  String? _refused;

  Future<void> _saveAs(BuildContext context) async {
    final why = widget.refusal?.call();
    setState(() => _refused = why);
    if (why != null) return;
    final config = widget.currentConfig();
    if (config == null) return;
    await showRenameDialog(
      context,
      title: 'Save as preset',
      action: 'Save',
      current: '',
      note: 'Kept in the project, so a workflow or another run can start from the same settings.',
      onSubmit: (name) => widget.controller.save(
        widget.projectId,
        Preset(kind: widget.kind, name: name.trim(), config: config),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final p = context.pal;
      final mine = [
        for (final preset in widget.controller.presetsOf(widget.projectId))
          if (preset.kind == widget.kind) preset,
      ];
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, size: 14, color: p.muted),
                const SizedBox(width: 8),
                SizedBox(
                  width: 56,
                  child: T('Preset', size: 11.5, color: p.muted),
                ),
                Expanded(
                  child: DropdownField<String>(
                    key: ValueKey('preset-pick${widget.idKey}'),
                    value: '',
                    items: [
                      (
                        '',
                        mine.isEmpty ? 'None saved yet' : 'Fill from a preset…',
                      ),
                      for (final preset in mine) (preset.name, preset.name),
                    ],
                    onChanged: mine.isEmpty
                        ? null
                        : (name) {
                            if (name.isEmpty) return;
                            setState(() => _refused = null);
                            widget.onApply(
                              mine.firstWhere((x) => x.name == name),
                            );
                          },
                  ),
                ),
                const SizedBox(width: 8),
                Btn(
                  key: ValueKey('preset-save-as${widget.idKey}'),
                  label: 'Save as preset…',
                  outlined: true,
                  onClick: () => _saveAs(context),
                ),
              ],
            ),
            if (_refused case final why?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: NoteBox(why, kind: NoteKind.warning),
              ),
          ],
        ),
      );
    },
  );
}
