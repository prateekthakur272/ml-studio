import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/text.dart';
import '../../core/persistence/project_sandbox.dart';
import '../../theme/theme.dart';
import '../notebooks/notebooks_controller.dart';
import '../playground/playground_widgets.dart';

/// What this project lets its own code do, in the project's settings. The
/// policy is the project's, kept by the app per project (`sandbox.json` in its folder).
class SandboxSettings extends StatelessWidget {
  const SandboxSettings({
    super.key,
    required this.project,
    required this.notebooks,
    this.pickFolder,
  });

  final Project project;
  final NotebooksController notebooks;

  /// Asks for a folder; the system's picker when null.
  final Future<String?> Function()? pickFolder;

  Future<void> _add(BuildContext context, ProjectSandbox now) async {
    final path = await (pickFolder ?? getDirectoryPath)();
    if (path == null || now.readable.contains(path)) return;
    await notebooks.setSandbox(
      project,
      now.copyWith(readable: [...now.readable, path]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: notebooks,
    builder: (context, _) {
      final p = context.pal;
      final now = notebooks.sandboxOf(project);
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 16, color: p.accent),
                const SizedBox(width: 8),
                const T('Sandbox', size: 13, weight: FontWeight.w600),
              ],
            ),
            const SizedBox(height: 6),
            T(
              'This project’s code (notebooks, and model files it loads) runs '
              'in a sandbox of its own. It can change only this project’s '
              'folder, and read only the project, its Python, the project’s '
              'datasets and models, and the folders below. The rest of your '
              'home folder is closed to it, and so are your environment '
              'variables.',
              size: 12,
              color: p.muted,
              maxLines: 6,
            ),
            const SizedBox(height: 10),
            CheckRow(
              key: const ValueKey('sandbox-network'),
              label: 'Allow network access (downloads, pip, web APIs)',
              value: now.network,
              onChanged: (v) =>
                  notebooks.setSandbox(project, now.copyWith(network: v)),
            ),
            if (now.network)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: T(
                  'Code in this project can send anything it can read to the '
                  'internet. Turn this on only for code you trust.',
                  size: 11.5,
                  color: p.warn,
                  maxLines: 3,
                ),
              ),
            const SizedBox(height: 4),
            T('More folders it may read', size: 12, color: p.muted),
            const SizedBox(height: 4),
            if (now.readable.isEmpty)
              T('None.', size: 12, color: p.muted)
            else
              for (final folder in now.readable)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(
                    children: [
                      Expanded(
                        child: MonoText(folder, size: 11.5, selectable: true),
                      ),
                      IconBtn(
                        key: ValueKey('sandbox-remove-$folder'),
                        tooltip: 'Stop allowing this folder',
                        icon: Icons.close_rounded,
                        size: 22,
                        iconSize: 13,
                        onClick: () => notebooks.setSandbox(
                          project,
                          now.copyWith(
                            readable: [
                              for (final f in now.readable)
                                if (f != folder) f,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                key: const ValueKey('sandbox-add'),
                label: 'Add a folder…',
                outlined: true,
                onClick: () => _add(context, now),
              ),
            ),
            const SizedBox(height: 6),
            T(
              'A change applies to kernels started after it: the ones '
              'running are stopped.',
              size: 11.5,
              color: p.muted,
            ),
          ],
        ),
      );
    },
  );
}
