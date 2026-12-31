import 'package:material_ui/material_ui.dart';

import '../../components/modifiers.dart';
import '../../theme/theme.dart';

/// The navigators of the left pane, as the icon strip above it picks them.
enum NavigatorTab {
  project('Project', Icons.folder_outlined),
  issues('Issues', Icons.warning_amber_rounded),
  runs('Runs', Icons.history_rounded);

  const NavigatorTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The navigation rail at the left edge: one icon for each navigator (the project's tree, its issues,
/// its runs), the chosen one on a pill. Issues carries a count when there are any; Runs a dot while something runs.
class NavigatorStrip extends StatelessWidget {
  const NavigatorStrip({
    super.key,
    required this.current,
    required this.onSelect,
    this.issues = 0,
    this.issuesAreErrors = false,
    this.busy = false,
  });

  /// How wide the rail is.
  static const width = 40.0;

  final NavigatorTab current;
  final ValueChanged<NavigatorTab> onSelect;
  final int issues;
  final bool issuesAreErrors;

  /// Something is running, shown on Runs.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: p.container,
        border: Border(right: BorderSide(color: p.border)),
      ),
      child: Column(
        children: [
          for (final tab in NavigatorTab.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: HoverBuilder(
                key: ValueKey('navigator-${tab.name}'),
                cursor: SystemMouseCursors.click,
                onTap: () => onSelect(tab),
                builder: (context, hovered) => Tooltip(
                  message: tab.label,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: current == tab
                          ? p.selected
                          : hovered
                          ? p.hover
                          : null,
                      borderRadius: BorderRadius.circular(kRadiusControl),
                    ),
                    child: Stack(
                      // The count sits over the corner, inside the rail's margin, so it is not cut.
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          tab.icon,
                          size: 18,
                          color: current == tab
                              ? p.selectedText
                              : hovered
                              ? p.text
                              : p.muted,
                        ),
                        if (tab == NavigatorTab.issues && issues > 0)
                          Positioned(
                            right: -3,
                            top: -3,
                            child: Container(
                              key: const ValueKey('navigator-issues-count'),
                              constraints: const BoxConstraints(
                                minWidth: 14,
                                minHeight: 14,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: issuesAreErrors ? p.err : p.warn,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                issues > 99 ? '99+' : '$issues',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.bg,
                                ),
                              ),
                            ),
                          ),
                        if (tab == NavigatorTab.runs && busy)
                          Positioned(
                            right: 3,
                            top: 3,
                            child: Container(
                              key: const ValueKey('navigator-runs-busy'),
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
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
