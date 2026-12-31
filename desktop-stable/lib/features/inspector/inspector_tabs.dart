import 'package:material_ui/material_ui.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// The inspectors of the right pane: the facts about what is selected, and help for it.
enum InspectorTab {
  details('Details', Icons.info_outline_rounded),
  help('Help', Icons.help_outline_rounded);

  const InspectorTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The switcher at the top of the right pane: one tray, the chosen inspector filled with the accent's tone.
class InspectorStrip extends StatelessWidget {
  const InspectorStrip({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final InspectorTab current;
  final ValueChanged<InspectorTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.field,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            for (final tab in InspectorTab.values)
              Expanded(
                child: HoverBuilder(
                  key: ValueKey('inspector-${tab.name}'),
                  cursor: SystemMouseCursors.click,
                  onTap: () => onSelect(tab),
                  builder: (context, hovered) {
                    final on = current == tab;
                    return Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: on
                            ? p.selected
                            : hovered
                            ? p.hover
                            : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              tab.icon,
                              size: 14,
                              color: on ? p.accent : p.muted,
                            ),
                            const SizedBox(width: 5),
                            T(
                              tab.label,
                              size: 12,
                              // One weight, so choosing never resizes it.
                              weight: FontWeight.w500,
                              color: on
                                  ? p.selectedText
                                  : (hovered ? p.text : p.muted),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
