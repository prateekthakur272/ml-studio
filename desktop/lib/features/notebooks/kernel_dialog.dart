import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'notebook_controller.dart';
import 'notebooks_controller.dart';

/// Which Python runs the notebooks of this project, and how to get one.
class KernelDialog extends StatefulWidget {
  const KernelDialog({
    super.key,
    required this.notebooks,
    required this.project,
    this.notebook,
  });

  final NotebooksController notebooks;
  final Project project;

  /// The notebook whose kernel can be shut down from here.
  final NotebookController? notebook;

  @override
  State<KernelDialog> createState() => _KernelDialogState();
}

class _KernelDialogState extends State<KernelDialog> {
  late String _path = widget.notebooks.chosenPython(widget.project) ?? '';
  final _extra = <String>{};

  NotebooksController get _n => widget.notebooks;

  Future<void> _create() async {
    final python = await _n.createEnvironment(_extra.toList());
    if (python != null && mounted) {
      // The project uses what was just made, unless it chose something else.
      if (_path.isEmpty) _n.setPython(widget.project, null);
      setState(() {});
      widget.notebook?.refreshKernel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: _n,
      builder: (context, _) {
        final creating = _n.envStatus == 'creating';
        final using = _n.pythonFor(widget.project);
        final kernel = widget.notebook?.kernel;
        return ModalScaffold(
          title: 'Python for notebooks',
          width: 620,
          onClose: () => Navigator.pop(context),
          actions: [
            Btn(
              key: const ValueKey('kernel-close'),
              label: 'Done',
              primary: true,
              onClick: creating ? null : () => Navigator.pop(context),
            ),
          ],
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoteBox(
                  using == null
                      ? 'No Python is set up for notebooks yet. Make one below, '
                            'or choose a Python you already have.'
                      : 'Cells run on $using'
                            '${kernel != null && kernel.pythonVersion.isNotEmpty ? ' (Python ${kernel.pythonVersion})' : ''}.',
                  kind: using == null ? NoteKind.warning : NoteKind.info,
                ),
                const SizedBox(height: 10),
                const T(
                  'Use a Python you have',
                  size: 12.5,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: LineField(
                        key: const ValueKey('kernel-python'),
                        value: _path,
                        mono: true,
                        hint: 'Path to python, with the ipykernel package installed',
                        onChanged: (v) => _path = v,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Btn(
                      label: 'Browse…',
                      outlined: true,
                      onClick: () async {
                        final file = await openFile();
                        if (file != null && mounted) {
                          setState(() => _path = file.path);
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    Btn(
                      key: const ValueKey('kernel-use'),
                      label: 'Use it',
                      outlined: true,
                      onClick: () {
                        _n.setPython(widget.project, _path);
                        widget.notebook?.shutdownKernel();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                T(
                  'It needs ipykernel (pip install ipykernel). The kernel '
                  'restarts when you change it.',
                  size: 11.5,
                  color: p.muted,
                  maxLines: 2,
                ),
                const SizedBox(height: 16),
                const T(
                  'Or make an environment for notebooks',
                  size: 12.5,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 4),
                T(
                  'A private Python with numpy, pandas, matplotlib, Pillow, '
                  'onnxruntime and ipykernel, made with uv in the app’s own '
                  'folder. This downloads packages from the internet.',
                  size: 11.5,
                  color: p.muted,
                  maxLines: 4,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  children: [
                    for (final (name, label) in optionalPackages)
                      SizedBox(
                        width: 170,
                        child: CheckRow(
                          label: label,
                          value: _extra.contains(name),
                          onChanged: creating
                              ? null
                              : (v) => setState(
                                  () => v
                                      ? _extra.add(name)
                                      : _extra.remove(name),
                                ),
                        ),
                      ),
                  ],
                ),
                Row(
                  children: [
                    Btn(
                      key: const ValueKey('kernel-create'),
                      label: _n.defaultEnvironmentExists
                          ? 'Update the environment'
                          : 'Create the environment',
                      primary: !_n.defaultEnvironmentExists,
                      outlined: _n.defaultEnvironmentExists,
                      onClick: creating || !_n.backend.ready ? null : _create,
                    ),
                    if (creating) ...[
                      const SizedBox(width: 8),
                      Btn(
                        label: 'Cancel',
                        outlined: true,
                        onClick: _n.cancelEnvironment,
                      ),
                    ],
                  ],
                ),
                if (creating) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: _n.envProgress > 0 ? _n.envProgress : null,
                    minHeight: 4,
                    backgroundColor: p.border,
                    color: p.accent,
                  ),
                ],
                if (_n.envError case final error?) ...[
                  const SizedBox(height: 8),
                  NoteBox(error, kind: NoteKind.warning),
                ],
                if (_n.envStatus == 'done')
                  const NoteBox('The environment is ready.'),
                if (_n.envLog.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 110),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: p.field,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.border),
                      ),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: MonoText(
                          _n.envLog.join('\n'),
                          size: 11,
                          color: p.muted,
                          maxLines: null,
                          softWrap: true,
                        ),
                      ),
                    ),
                  ),
                if (widget.notebook != null &&
                    kernel != null &&
                    kernel.running) ...[
                  const SizedBox(height: 16),
                  Btn(
                    key: const ValueKey('kernel-shutdown'),
                    label: 'Shut down this notebook’s kernel',
                    outlined: true,
                    onClick: widget.notebook!.shutdownKernel,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
