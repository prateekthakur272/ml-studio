import 'package:material_ui/material_ui.dart';

import '../../app/commands/app_command.dart';
import '../../app/commands/native_menu_bar.dart' show isMacPlatform;
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// Every command that has a shortcut, from the same list the menus are built from.
class ShortcutsDialog extends StatelessWidget {
  const ShortcutsDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final groups = <String, List<CommandSpec>>{};
    for (final spec in kCommandSpecs) {
      if (spec.shortcut != null) {
        groups.putIfAbsent(spec.category, () => []).add(spec);
      }
    }
    return ModalScaffold(
      title: 'Keyboard Shortcuts',
      width: 520,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        Btn(
          label: 'Close',
          primary: true,
          height: 32,
          onClick: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: T(
                group.key.toUpperCase(),
                size: 10.5,
                weight: FontWeight.w700,
                color: p.muted,
              ),
            ),
            for (final spec in group.value)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: T(spec.title, size: 12.5, maxLines: 1)),
                    T(
                      spec.shortcut!.label(isMac: isMacPlatform),
                      size: 12,
                      color: p.muted,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
