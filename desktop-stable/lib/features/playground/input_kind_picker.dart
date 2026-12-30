import 'package:material_ui/material_ui.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'model_tool.dart';
import 'playground_controller.dart';
import 'playground_options.dart';

IconData kindIcon(PlaygroundMode m) => switch (m) {
  PlaygroundMode.image => Icons.image_outlined,
  PlaygroundMode.camera => Icons.videocam_outlined,
  PlaygroundMode.text => Icons.notes_rounded,
  PlaygroundMode.tensors => Icons.data_array_rounded,
};

/// Why [m] cannot be chosen in [tool], in plain words; null when it can. The model decides most of it; Benchmark and
/// Compare also cannot take a camera, whose input changes with every frame.
String? kindBlockedReason(
  PlaygroundController c,
  ModelTool tool,
  PlaygroundMode m,
) {
  final model = c.unavailableReason(m);
  if (model != null) return model;
  if (m == PlaygroundMode.camera && tool != ModelTool.playground) {
    return 'A camera input changes with every frame, so it cannot be '
        '${tool == ModelTool.benchmark ? 'timed' : 'compared'}.';
  }
  return null;
}

/// Chooses what kind of input the model is fed: a picture, a camera, text or tensors. It sits directly above that
/// input, in the input pane of each panel. A kind that cannot be chosen is dimmed, and the reason is written under
/// the picker, where it can be read without hovering.
class InputKindPicker extends StatelessWidget {
  const InputKindPicker({
    super.key,
    required this.controller,
    required this.tool,
  });

  final PlaygroundController controller;
  final ModelTool tool;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = controller;
    final blocked = {
      for (final m in PlaygroundMode.values) m: kindBlockedReason(c, tool, m),
    };
    final reasons = [
      for (final m in PlaygroundMode.values)
        if (blocked[m] != null) '${m.label}: ${blocked[m]}',
    ];
    final locked = switch (tool) {
      ModelTool.playground =>
        c.running || c.cameraStatus == CameraStatus.streaming,
      ModelTool.benchmark => c.benchmark.running,
      ModelTool.compare => c.compare.running,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: T(
              'INPUT KIND',
              size: 10.5,
              weight: FontWeight.w600,
              color: p.muted,
              letterSpacing: 0.6,
            ),
          ),
          Container(
            key: const ValueKey('input-kind-picker'),
            height: 40,
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                for (final (i, m) in PlaygroundMode.values.indexed) ...[
                  if (i > 0) Container(width: 1, color: p.border),
                  Expanded(
                    child: _Kind(
                      key: ValueKey('kind-${m.name}'),
                      mode: m,
                      selected: c.mode == m,
                      reason: blocked[m],
                      locked: locked,
                      onTap: () => c.setMode(m),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (reasons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 12,
                      color: p.muted,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: T(
                      reasons.join('\n'),
                      key: const ValueKey('input-kind-reasons'),
                      size: 11,
                      color: p.muted,
                      maxLines: 6,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Kind extends StatelessWidget {
  const _Kind({
    super.key,
    required this.mode,
    required this.selected,
    required this.reason,
    required this.locked,
    required this.onTap,
  });

  final PlaygroundMode mode;
  final bool selected;
  final String? reason;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final off = reason != null;
    final enabled = !off && !locked;
    final color = off
        ? p.muted.withValues(alpha: 0.45)
        : selected
        ? p.accent
        : p.text;
    return Tooltip(
      message: reason ?? mode.subtitle,
      child: HoverBuilder(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onTap: enabled ? onTap : null,
        builder: (context, hovered) => Container(
          decoration: BoxDecoration(
            color: selected
                ? p.accent.withValues(alpha: 0.12)
                : hovered && enabled
                ? p.hover
                : null,
            border: Border(
              bottom: BorderSide(
                color: selected ? p.accent : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(kindIcon(mode), size: 15, color: color),
              const SizedBox(height: 2),
              T(
                mode.label,
                size: 10.5,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
