import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show KernelState;

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../core/persistence/project_env.dart';
import '../../core/persistence/project_sandbox.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart';
import 'notebook_controller.dart';
import 'notebooks_controller.dart';

/// Which Python runs this project's notebooks, and how they are confined.
class KernelDialog extends StatefulWidget {
  const KernelDialog({
    super.key,
    required this.notebooks,
    required this.project,
    this.notebook,
    this.onManagePackages,
  });

  final NotebooksController notebooks;
  final Project project;

  /// The notebook whose kernel can be shut down from here.
  final NotebookController? notebook;

  /// Opens the project's package manager, where its environment is made and
  /// changed. No button when null.
  final VoidCallback? onManagePackages;

  @override
  State<KernelDialog> createState() => _KernelDialogState();
}

class _KernelDialogState extends State<KernelDialog> {
  late String _path = widget.notebooks.chosenPython(widget.project) ?? '';

  NotebooksController get _n => widget.notebooks;

  /// How this project's code is confined, and the network switch.
  Widget _sandbox(BuildContext context, KernelState? kernel) {
    final p = context.pal;
    final policy = _n.sandboxOf(widget.project);
    final unconfined = kernel != null && kernel.running && !kernel.confined;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                unconfined ? Icons.gpp_maybe_outlined : Icons.shield_outlined,
                size: 15,
                color: unconfined ? p.warn : p.accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: T(
                  unconfined
                      ? 'Not sandboxed: ${kernel.sandbox.replaceFirst('none: ', '')}.'
                      : 'Sandboxed by this project: it can change only the '
                            'project’s folder and read only what the project '
                            'allows.',
                  size: 12,
                  maxLines: 3,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          CheckRow(
            key: const ValueKey('kernel-network'),
            label:
                'Allow network access for this project (applies to every '
                'notebook in it)',
            value: policy.network,
            onChanged: (v) => _n.setSandbox(
              widget.project,
              ProjectSandbox(network: v, readable: policy.readable),
            ),
          ),
          T(
            'The folders it may read are in the project’s settings.',
            size: 11,
            color: p.muted,
          ),
        ],
      ),
    );
  }

  /// This project's own environment, made and changed in the package manager.
  Widget _environment(BuildContext context) {
    final p = context.pal;
    final has = ProjectEnv.exists(widget.project.rootPath);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(
            has
                ? Icons.check_circle_outline_rounded
                : Icons.inventory_2_outlined,
            size: 16,
            color: has ? p.ok : p.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: T(
              has
                  ? 'This project has its own Python environment. Its '
                        'packages belong to this project alone.'
                  : 'This project has no Python environment yet. Make one in '
                        'the package manager: a private Python and the '
                        'packages you choose, for this project only.',
              size: 12,
              maxLines: 4,
            ),
          ),
          if (widget.onManagePackages != null) ...[
            const SizedBox(width: 8),
            Btn(
              key: const ValueKey('kernel-packages'),
              label: has ? 'Packages…' : 'Create it…',
              primary: !has,
              outlined: has,
              onClick: () {
                Navigator.pop(context);
                widget.onManagePackages!();
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: _n,
      builder: (context, _) {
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
              onClick: () => Navigator.pop(context),
            ),
          ],
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoteBox(
                  using == null
                      ? 'No Python is set up for this project yet. Make an '
                            'environment for it below, or choose a Python you '
                            'already have.'
                      : 'Cells run on $using'
                            '${kernel != null && kernel.pythonVersion.isNotEmpty ? ' (Python ${kernel.pythonVersion})' : ''}.',
                  kind: using == null ? NoteKind.warning : NoteKind.info,
                ),
                const SizedBox(height: 10),
                _sandbox(context, kernel),
                const SizedBox(height: 10),
                _environment(context),
                const SizedBox(height: 14),
                const T(
                  'Or use a Python you have',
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
                  'A Python you choose is used instead of the project’s own '
                  'environment. It needs ipykernel (pip install ipykernel). '
                  'The kernel restarts when you change it. Clear the box and '
                  'press “Use it” to go back.',
                  size: 11.5,
                  color: p.muted,
                  maxLines: 4,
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
