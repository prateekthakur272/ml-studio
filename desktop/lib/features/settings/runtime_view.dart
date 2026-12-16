import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'preferences_sections.dart';

/// Python worker status, controls, and appearance preferences styled after DevSpace.
class RuntimeView extends StatelessWidget {
  const RuntimeView({
    super.key,
    required this.worker,
    required this.themeController,
  });

  final WorkerManager worker;
  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final info = worker.info;
    final state = worker.state;
    final busy = state == WorkerState.starting || state == WorkerState.stopping;
    final statusColor = switch (state) {
      WorkerState.ready => p.ok,
      WorkerState.failed => p.err,
      WorkerState.stopped => p.muted,
      WorkerState.starting || WorkerState.stopping => p.warn,
    };

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const T('Settings', size: 18, weight: FontWeight.w700),
                const SizedBox(height: 4),
                T(
                  'Configure desktop appearance and inspect the local Python worker runtime.',
                  size: 12.5,
                  color: p.muted,
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const T(
                        'Appearance & Theme',
                        size: 13.5,
                        weight: FontWeight.w600,
                      ),
                      const SizedBox(height: 3),
                      T(
                        'Choose your preferred desktop interface theme mode.',
                        size: 12,
                        color: p.muted,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _ThemeOptionCard(
                              title: 'System',
                              subtitle: 'Match OS look',
                              icon: Icons.brightness_auto_rounded,
                              selected:
                                  themeController.mode == ThemeMode.system,
                              onTap: () =>
                                  themeController.mode = ThemeMode.system,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ThemeOptionCard(
                              title: 'Dark',
                              subtitle: 'Charcoal palette',
                              icon: Icons.dark_mode_rounded,
                              selected: themeController.mode == ThemeMode.dark,
                              onTap: () =>
                                  themeController.mode = ThemeMode.dark,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ThemeOptionCard(
                              title: 'Light',
                              subtitle: 'Daylight palette',
                              icon: Icons.light_mode_rounded,
                              selected: themeController.mode == ThemeMode.light,
                              onTap: () =>
                                  themeController.mode = ThemeMode.light,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const T(
                            'Runtime',
                            size: 13.5,
                            weight: FontWeight.w600,
                          ),
                          const Spacer(),
                          StatusPill(
                            label: 'Worker: ${state.name}',
                            color: statusColor,
                            dot: true,
                          ),
                        ],
                      ),
                      if (worker.error case final error?) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.err.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: p.err.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              T(
                                '${error.message} (ref ${error.diagnosticId})',
                                size: 12.5,
                                weight: FontWeight.w500,
                                color: p.err,
                                maxLines: 4,
                              ),
                              if (error.details case final details?) ...[
                                const SizedBox(height: 6),
                                MonoText(
                                  details,
                                  size: 11.5,
                                  color: p.text,
                                  selectable: true,
                                  maxLines: 8,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (state == WorkerState.ready && info != null) ...[
                        const SizedBox(height: 14),
                        _DetailRow(
                          label: 'Python',
                          value:
                              'Python ${info.pythonVersion} · ${info.pythonExecutable}',
                          mono: true,
                        ),
                        const SizedBox(height: 8),
                        _DetailRow(
                          label: 'Worker version',
                          value: 'Worker version ${info.workerVersion}',
                          mono: true,
                        ),
                        const SizedBox(height: 8),
                        _DetailRow(
                          label: 'Installed frameworks',
                          value: info.frameworks.isEmpty
                              ? 'none detected'
                              : info.frameworks.join(', '),
                        ),
                        const SizedBox(height: 8),
                        _DetailRow(
                          label: 'Model formats',
                          value: info.supportedFormats.isEmpty
                              ? 'none yet'
                              : info.supportedFormats.join(', '),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Btn(
                            icon: Icons.refresh_rounded,
                            label: state == WorkerState.ready
                                ? 'Restart worker'
                                : 'Start worker',
                            primary: true,
                            onClick: busy ? null : worker.restart,
                          ),
                          Btn(
                            icon: Icons.stop_rounded,
                            label: 'Stop worker',
                            outlined: true,
                            danger: true,
                            onClick: state == WorkerState.ready
                                ? worker.stop
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const PreferencesSections(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? p.accent.withValues(alpha: 0.12)
              : (hovered ? p.hover : p.field),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? p.accent : p.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: selected ? p.accent : p.muted),
                const Spacer(),
                if (selected)
                  Icon(Icons.check_circle_rounded, size: 15, color: p.accent),
              ],
            ),
            const SizedBox(height: 10),
            T(
              title,
              size: 13,
              weight: FontWeight.w600,
              color: selected ? p.accent : p.text,
            ),
            const SizedBox(height: 2),
            T(subtitle, size: 11.5, color: p.muted),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(label, size: 11, weight: FontWeight.w600, color: p.muted),
          const SizedBox(height: 3),
          if (mono)
            MonoText(value, size: 12, selectable: true, maxLines: 2)
          else
            SelectableText(
              value,
              style: TextStyle(fontSize: 12.5, color: p.text),
            ),
        ],
      ),
    );
  }
}
