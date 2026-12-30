import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../theme/theme.dart';

/// The navigators of the left pane, as the icon strip above it picks them.
enum NavigatorTab {
  project('Project', Icons.folder_outlined),
  find('Find', Icons.search_rounded),
  issues('Issues', Icons.warning_amber_rounded),
  runs('Runs', Icons.history_rounded);

  const NavigatorTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The row of icons at the top of the left pane that chooses what it shows: the project's tree, a search of it, its
/// issues, and its runs. Issues carries a count when there are any.
class NavigatorStrip extends StatelessWidget {
  const NavigatorStrip({
    super.key,
    required this.current,
    required this.onSelect,
    this.issues = 0,
    this.issuesAreErrors = false,
    this.busy = false,
  });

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
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          for (final tab in NavigatorTab.values)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: IconBtn(
                key: ValueKey('navigator-${tab.name}'),
                tooltip: tab.label,
                size: 26,
                iconSize: 15,
                active: current == tab,
                onClick: () => onSelect(tab),
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        tab.icon,
                        size: 15,
                        color: current == tab ? p.accent : p.muted,
                      ),
                      if (tab == NavigatorTab.issues && issues > 0)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            key: const ValueKey('navigator-issues-count'),
                            constraints: const BoxConstraints(
                              minWidth: 13,
                              minHeight: 13,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: issuesAreErrors ? p.err : p.warn,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: p.panel, width: 1.5),
                            ),
                            child: Text(
                              issues > 99 ? '99+' : '$issues',
                              style: const TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      if (tab == NavigatorTab.runs && busy)
                        Positioned(
                          right: 2,
                          top: 2,
                          child: Container(
                            key: const ValueKey('navigator-runs-busy'),
                            width: 6,
                            height: 6,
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
        ],
      ),
    );
  }
}
