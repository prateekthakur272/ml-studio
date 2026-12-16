import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'playground_controller.dart';
import 'playground_widgets.dart';

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:'
    '${t.minute.toString().padLeft(2, '0')}:'
    '${t.second.toString().padLeft(2, '0')}';

/// The last runs with their timings; click one to show its result again.
class HistoryStrip extends StatelessWidget {
  const HistoryStrip({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final runs = controller.history;
    return DrawTopBorder(
      color: p.border,
      child: Container(
        height: 92,
        color: p.sidebar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 0),
              child: Row(
                children: [
                  T(
                    'HISTORY',
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: p.muted,
                    letterSpacing: 0.7,
                  ),
                  const SizedBox(width: 8),
                  T(
                    '${runs.length} of last ${controller.maxHistory} runs',
                    size: 11,
                    color: p.muted,
                  ),
                  const Spacer(),
                  if (runs.isNotEmpty)
                    Btn(
                      label: 'Clear',
                      height: 22,
                      outlined: true,
                      onClick: controller.clearHistory,
                    ),
                ],
              ),
            ),
            Expanded(
              child: runs.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: T(
                        'Runs appear here with their timings.',
                        size: 12,
                        color: p.muted,
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('history-list'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                      itemCount: runs.length,
                      itemBuilder: (context, i) => _RunCell(
                        record: runs[i],
                        selected: runs[i].id == controller.shownRunId,
                        onTap: () => controller.showRun(runs[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RunCell extends StatelessWidget {
  const _RunCell({
    required this.record,
    required this.selected,
    required this.onTap,
  });

  final RunRecord record;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        width: 200,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? p.accent.withValues(alpha: 0.12)
              : (hovered ? p.hover : p.panel),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: 0.6) : p.border,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: record.ok ? p.ok : p.err,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                MonoText('#${record.id}', size: 11, color: p.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: MonoText(
                    _clock(record.time),
                    size: 11,
                    color: p.muted,
                  ),
                ),
                Flexible(
                  child: T(
                    record.mode.label,
                    size: 11,
                    weight: FontWeight.w500,
                    maxLines: 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            if (record.ok)
              Row(
                children: [
                  MonoText(
                    fmtMs(record.totalMs),
                    size: 12,
                    weight: FontWeight.w600,
                    color: p.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: T(
                      record.headline ?? shortProvider(record.provider),
                      size: 11.5,
                      color: p.muted,
                      maxLines: 1,
                    ),
                  ),
                ],
              )
            else
              T(
                'Failed: ${record.error?.message ?? ''}',
                size: 11.5,
                color: p.err,
                maxLines: 1,
              ),
          ],
        ),
      ),
    );
  }
}
