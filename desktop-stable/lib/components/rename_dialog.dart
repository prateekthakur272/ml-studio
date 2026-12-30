import 'package:material_ui/material_ui.dart';

import '../features/playground/playground_widgets.dart';
import '../theme/theme.dart';
import 'buttons.dart';
import 'layout.dart';
import 'text.dart';

/// Asks for a new name. [onSubmit] does the renaming and returns what went
/// wrong, in words, or null when it worked: the dialog stays open on an error
/// so the name can be fixed.
Future<bool> showRenameDialog(
  BuildContext context, {
  required String title,
  required String current,
  String suffix = '',
  required Future<String?> Function(String name) onSubmit,
  String? note,
  String action = 'Rename',
}) async {
  final done = await showDialog<bool>(
    context: context,
    builder: (context) => _RenameDialog(
      title: title,
      current: current,
      suffix: suffix,
      note: note,
      action: action,
      onSubmit: onSubmit,
    ),
  );
  return done == true;
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({
    required this.title,
    required this.current,
    this.suffix = '',
    required this.onSubmit,
    this.note,
    this.action = 'Rename',
  });

  final String title;
  final String current;
  final String suffix;
  final String? note;

  /// What the confirming button says: Rename, Save, Make...
  final String action;
  final Future<String?> Function(String name) onSubmit;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late String _name = widget.current;
  String? _problem;
  bool _working = false;

  Future<void> _submit() async {
    if (_working) return;
    if (_name.trim() == widget.current) {
      Navigator.pop(context, false); // unchanged
      return;
    }
    setState(() {
      _working = true;
      _problem = null;
    });
    final problem = await widget.onSubmit(_name);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _working = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ModalScaffold(
      title: widget.title,
      width: 440,
      onClose: () => Navigator.pop(context, false),
      actions: [
        Btn(label: 'Cancel', onClick: () => Navigator.pop(context, false)),
        Btn(
          key: const ValueKey('rename-confirm'),
          label: widget.action,
          primary: true,
          onClick: _working ? null : _submit,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: LineField(
                  key: const ValueKey('rename-field'),
                  value: _name,
                  autofocus: true,
                  selectAll: true,
                  onChanged: (v) => _name = v,
                  onSubmitted: (_) => _submit(),
                ),
              ),
              if (widget.suffix.isNotEmpty) ...[
                const SizedBox(width: 6),
                T(widget.suffix, size: 12.5, color: p.muted),
              ],
            ],
          ),
          if (_problem case final problem?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: T(problem, size: 12, color: p.err, maxLines: 3),
            ),
          if (widget.note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: T(note, size: 11.5, color: p.muted, maxLines: 3),
            ),
        ],
      ),
    );
  }
}
