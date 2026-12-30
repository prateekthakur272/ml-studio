import 'package:material_ui/material_ui.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// The inspectors of the right pane: the facts about what is selected, help for it, and what has been run on it.
enum InspectorTab {
  details('Details', Icons.info_outline_rounded),
  help('Help', Icons.help_outline_rounded),
  history('History', Icons.history_rounded);

  const InspectorTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The row of tabs at the top of the right pane.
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
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          for (final tab in InspectorTab.values)
            Expanded(
              child: HoverBuilder(
                key: ValueKey('inspector-${tab.name}'),
                cursor: SystemMouseCursors.click,
                onTap: () => onSelect(tab),
                builder: (context, hovered) => Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: current == tab ? p.accent : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          tab.icon,
                          size: 13,
                          color: current == tab ? p.accent : p.muted,
                        ),
                        const SizedBox(width: 5),
                        T(
                          tab.label,
                          size: 11.5,
                          weight: current == tab
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: current == tab
                              ? p.text
                              : (hovered ? p.text : p.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
