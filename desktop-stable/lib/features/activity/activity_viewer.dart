import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// One thing the app is doing for the open project: a training, an install, a workflow.
class Activity {
  const Activity({
    required this.id,
    required this.title,
    this.detail,
    this.progress,
    this.icon = Icons.sync_rounded,
    this.onCancel,
  });

  final String id;
  final String title;

  /// What it is doing now, in a few words.
  final String? detail;

  /// 0 to 1, or null when it cannot say.
  final double? progress;
  final IconData icon;
  final VoidCallback? onCancel;
}

/// The strip in the middle of the toolbar that says what the app is doing, like a build system's activity viewer: the
/// project and the open editor when nothing is going on, and, when something is, what it is, how far it has got, and
/// a way to see the rest and cancel them.
class ActivityViewer extends StatelessWidget {
  const ActivityViewer({
    super.key,
    required this.activities,
    required this.idle,
  });

  final List<Activity> activities;

  /// What to say when nothing is going on (the project and the open editor).
  final List<String> idle;

  Future<void> _list(BuildContext context) {
    final box = context.findRenderObject() as RenderBox;
    final at = box.localToGlobal(Offset(box.size.width / 2, box.size.height));
    return showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) => _ActivityList(at: at, activities: activities),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final first = activities.isEmpty ? null : activities.first;
    final progress = first?.progress;
    return HoverBuilder(
      key: const ValueKey('activity-viewer'),
      cursor: activities.isEmpty
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onTap: activities.isEmpty ? null : () => _list(context),
      builder: (context, hovered) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 520),
        child: Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: p.field,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: first != null && hovered ? p.accent : p.border,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (first != null && progress != null)
                  Positioned(
                    left: -10,
                    right: -10,
                    bottom: -1,
                    child: LinearProgressIndicator(
                      key: const ValueKey('activity-progress'),
                      value: progress.clamp(0.0, 1.0),
                      minHeight: 2,
                      color: p.accent,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (first == null) ...[
                      Flexible(
                        child: T(
                          idle.join('  ›  '),
                          size: 11.5,
                          color: p.muted,
                          maxLines: 1,
                        ),
                      ),
                    ] else ...[
                      SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: T(
                          [
                            first.title,
                            if (first.detail != null) first.detail!,
                          ].join('  ·  '),
                          size: 11.5,
                          maxLines: 1,
                        ),
                      ),
                      if (progress != null) ...[
                        const SizedBox(width: 8),
                        T(
                          '${(progress.clamp(0.0, 1.0) * 100).round()}%',
                          size: 11,
                          color: p.muted,
                        ),
                      ],
                      if (activities.length > 1) ...[
                        const SizedBox(width: 8),
                        T(
                          '+${activities.length - 1}',
                          key: const ValueKey('activity-more'),
                          size: 11,
                          color: p.accent,
                        ),
                      ],
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({required this.at, required this.activities});

  final Offset at;
  final List<Activity> activities;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Stack(
      children: [
        Positioned(
          left: (at.dx - 210).clamp(8.0, double.infinity),
          top: at.dy + 6,
          width: 420,
          child: Material(
            color: p.panel,
            elevation: 8,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              key: const ValueKey('activity-list'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: p.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in activities)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(a.icon, size: 14, color: p.accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                T(a.title, size: 12.5, weight: FontWeight.w600),
                                if (a.detail != null)
                                  T(
                                    a.detail!,
                                    size: 11.5,
                                    color: p.muted,
                                    maxLines: 2,
                                  ),
                                if (a.progress != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: LinearProgressIndicator(
                                      value: a.progress!.clamp(0.0, 1.0),
                                      minHeight: 3,
                                      color: p.accent,
                                      backgroundColor: p.border,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (a.onCancel != null)
                            IconBtn(
                              key: ValueKey('cancel-${a.id}'),
                              tooltip: 'Cancel',
                              icon: Icons.stop_rounded,
                              size: 24,
                              iconSize: 14,
                              onClick: () {
                                a.onCancel!();
                                Navigator.pop(context);
                              },
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
