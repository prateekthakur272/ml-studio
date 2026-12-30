import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/text.dart';
import '../../theme/theme.dart';

/// What the status bar says about the Python runtime: a dot and a word ("Runtime ready", "starting", "stopped", "failed"),
/// with the reason on hover. Clicking a stopped or failed runtime starts it again. Like an IDE's language-server note.
class WorkerStatus extends StatelessWidget {
  const WorkerStatus({super.key, required this.worker});

  final WorkerManager worker;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return StreamBuilder<WorkerState>(
      stream: worker.changes,
      initialData: worker.state,
      builder: (context, snapshot) {
        final state = snapshot.data ?? worker.state;
        final (color, label, tip) = switch (state) {
          WorkerState.ready => (
            p.ok,
            'Runtime ready',
            'The Python runtime is running.',
          ),
          WorkerState.starting => (
            p.warn,
            'Runtime starting…',
            'The Python runtime is starting.',
          ),
          WorkerState.stopping => (
            p.warn,
            'Runtime stopping…',
            'The Python runtime is stopping.',
          ),
          WorkerState.stopped => (
            p.muted,
            'Runtime idle',
            'Its services start when something needs them. Click to start now.',
          ),
          WorkerState.failed => (
            p.err,
            'Runtime failed',
            '${worker.error?.message ?? 'The runtime did not start.'} Click to try again.',
          ),
        };
        final canStart =
            state == WorkerState.stopped || state == WorkerState.failed;
        return Tooltip(
          message: tip,
          child: MouseRegion(
            cursor: canStart ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              key: const ValueKey('worker-status'),
              onTap: canStart ? () => worker.start() : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 12),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  T(label, size: 11, color: p.muted, maxLines: 1),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
