import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../app/app_services.dart';
import '../../app/commands/app_command.dart';
import '../agents/agents_page.dart';
import '../playground/playground_widgets.dart' show Segmented, SegmentItem;
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'preferences_sections.dart';

/// What the worker can do, in the words of the features it serves, and what
/// is missing when it cannot.
const _capabilities = [
  ('inference.run', 'Run models', 'needs onnxruntime'),
  ('inference.image', 'Pictures', 'needs pillow'),
  ('inference.text', 'Text', 'needs tokenizers'),
  ('inference.camera', 'Camera', 'needs opencv'),
  ('inference.llm', 'Chat with GGUF', 'needs llama-cpp-python'),
];

/// A plain-text account of the worker, for a bug report.
String runtimeDiagnostics(WorkerManager worker) {
  final info = worker.info;
  final error = worker.error;
  return [
    'ML Studio runtime diagnostics',
    'System: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    'Worker: ${worker.state.name}'
        '${worker.processId == null ? '' : ' (process ${worker.processId})'}',
    if (error != null) ...[
      'Error: ${error.code.wireName} ${error.message} (ref ${error.diagnosticId})',
      if (error.details != null) 'Details: ${error.details}',
    ],
    if (info != null) ...[
      info.isNative
          ? 'Runtime program (not a project’s Python): ${info.pythonExecutable} (built with Python ${info.pythonVersion})'
          : 'Runtime’s own Python (not a project’s): ${info.pythonVersion} at ${info.pythonExecutable}',
      'Worker version: ${info.workerVersion}',
      'Frameworks: ${info.frameworks.join(', ')}',
      'Formats: ${info.supportedFormats.join(', ')}',
      'Operations: ${info.supportedOperations.join(', ')}',
    ],
  ].join('\n');
}

enum _Section {
  appearance('Appearance', Icons.palette_outlined),
  runtime('Runtime', Icons.memory_rounded),
  startup('Startup', Icons.rocket_launch_outlined),
  agents('Agents', Icons.smart_toy_outlined),
  updates('Updates', Icons.update_rounded),
  storage('Storage', Icons.folder_outlined),
  about('About', Icons.info_outline_rounded);

  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Settings: a list of sections beside the cards, the Python worker's state and
/// what it can do, and where data is kept.
class RuntimeView extends StatefulWidget {
  const RuntimeView({
    super.key,
    required this.worker,
    required this.themeController,
  });

  final WorkerManager worker;
  final ThemeController themeController;

  @override
  State<RuntimeView> createState() => _RuntimeViewState();
}

class _RuntimeViewState extends State<RuntimeView> {
  late _Section _current;
  StreamSubscription<WorkerState>? _changes;

  @override
  void initState() {
    super.initState();
    // A worker that failed is why most people open Settings: start on its page.
    _current = widget.worker.state == WorkerState.failed
        ? _Section.runtime
        : _Section.appearance;
    _changes = widget.worker.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(RuntimeView old) {
    super.didUpdateWidget(old);
    if (old.worker != widget.worker) {
      _changes?.cancel();
      _changes = widget.worker.changes.listen((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  /// The page of the section chosen: a title and its card, nothing else.
  Widget _page(_Section section) {
    final p = context.pal;
    return ListView(
      key: ValueKey('settings-page-${section.name}'),
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Icon(section.icon, size: 20, color: p.accent),
                      const SizedBox(width: 10),
                      T(section.label, size: 20, weight: FontWeight.w600),
                    ],
                  ),
                ),
                switch (section) {
                  _Section.appearance => _AppearanceCard(
                    themeController: widget.themeController,
                  ),
                  _Section.runtime => _RuntimeCard(worker: widget.worker),
                  _Section.startup => const StartupCard(),
                  _Section.agents => const AgentsCard(),
                  _Section.updates => const UpdatesCard(),
                  _Section.storage => const _StorageCard(),
                  _Section.about => const AboutCard(),
                },
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 760;
        if (!wide) {
          // Too narrow for a list beside the page: the sections are a row above it.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Segmented<_Section>(
                    tint: true,
                    value: _current,
                    onChanged: (v) => setState(() => _current = v),
                    items: [
                      for (final section in _Section.values)
                        SegmentItem(
                          section,
                          section.label,
                          icon: section.icon,
                          key: ValueKey('settings-${section.name}'),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: _page(_current)),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DrawRightBorder(
              color: p.border,
              child: Container(
                width: 200,
                color: p.sidebar,
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
                      child: T('Settings', size: 16, weight: FontWeight.w700),
                    ),
                    for (final section in _Section.values)
                      _NavItem(
                        section: section,
                        selected: section == _current,
                        onTap: () => setState(() => _current = section),
                        badge:
                            section == _Section.runtime &&
                                widget.worker.state == WorkerState.failed
                            ? p.err
                            : null,
                      ),
                  ],
                ),
              ),
            ),
            Expanded(child: _page(_current)),
          ],
        );
      },
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.section,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final _Section section;
  final bool selected;
  final VoidCallback onTap;
  final Color? badge;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        key: ValueKey('settings-${section.name}'),
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? p.selected
              : hovered
              ? p.hover
              : Colors.transparent,
          borderRadius: BorderRadius.circular(kRadiusControl),
        ),
        child: Row(
          children: [
            Icon(
              section.icon,
              size: 16,
              color: selected ? p.selectedText : p.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: T(
                section.label,
                size: 12.5,
                weight: FontWeight.w500,
                color: selected ? p.selectedText : p.text,
              ),
            ),
            if (badge != null)
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: badge, shape: BoxShape.circle),
              ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({required this.themeController});

  final ThemeController themeController;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: themeController,
    builder: (context, _) => SettingsCard(
      title: 'Appearance',
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Segmented<ThemeMode>(
            tint: true,
            value: themeController.mode,
            onChanged: (mode) => themeController.mode = mode,
            items: const [
              SegmentItem(
                ThemeMode.system,
                'System',
                icon: Icons.brightness_auto_rounded,
              ),
              SegmentItem(
                ThemeMode.dark,
                'Dark',
                icon: Icons.dark_mode_rounded,
              ),
              SegmentItem(
                ThemeMode.light,
                'Light',
                icon: Icons.light_mode_rounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        T(
          switch (themeController.mode) {
            ThemeMode.system => 'Follows the look of the operating system.',
            ThemeMode.dark => 'The charcoal palette.',
            ThemeMode.light => 'The daylight palette.',
          },
          size: 12,
          color: context.pal.muted,
        ),
      ],
    ),
  );
}

class _RuntimeCard extends StatelessWidget {
  const _RuntimeCard({required this.worker});

  final WorkerManager worker;

  /// What to do about a failure, by what kind it is.
  static String _advice(AppError error) => switch (error.code) {
    ErrorCode.dependencyMissing =>
      'The worker could not be started from this installation. If you build '
          'ML Studio from source, run `python scripts/dev.py setup`.',
    ErrorCode.workerDisconnected =>
      'The worker stopped. Start it again; if it keeps stopping, copy the '
          'diagnostics into a bug report.',
    _ =>
      'Try starting the worker again. If it keeps failing, copy the '
          'diagnostics into a bug report.',
  };

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    final info = worker.info;
    final state = worker.state;
    final error = worker.error;
    final busy = state == WorkerState.starting || state == WorkerState.stopping;
    final statusColor = switch (state) {
      WorkerState.ready => p.ok,
      WorkerState.failed => p.err,
      WorkerState.stopped => p.muted,
      WorkerState.starting || WorkerState.stopping => p.warn,
    };
    final summary = switch (state) {
      WorkerState.ready =>
        'Running${worker.processId == null ? '' : ' as process ${worker.processId}'}. '
            'Models, datasets, evaluation and chat run here.',
      WorkerState.starting =>
        'Starting. The first start can take a few seconds.',
      WorkerState.stopping => 'Stopping…',
      WorkerState.stopped =>
        'Not running. Inspecting models works without it; running, '
            'datasets, evaluation and chat need it.',
      WorkerState.failed => 'Not running. The problem is below.',
    };

    return SettingsCard(
      title: 'Runtime',
      trailing: StatusPill(
        label: 'Worker: ${state.name}',
        color: statusColor,
        dot: true,
      ),
      children: [
        Row(
          children: [
            if (busy) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: T(summary, size: 12.5, color: p.muted, maxLines: 3),
            ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.err.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(
                    error.message,
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: p.err,
                    maxLines: 4,
                  ),
                  const SizedBox(height: 4),
                  T(_advice(error), size: 12, maxLines: 5),
                  if (error.details case final details?) ...[
                    const SizedBox(height: 8),
                    SelectableText(
                      details,
                      style: TextStyle(
                        fontFamily: kMonoFontFamily,
                        fontSize: 11.5,
                        color: p.text,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  T(
                    'Reference ${error.diagnosticId}',
                    size: 11,
                    color: p.muted,
                  ),
                ],
              ),
            ),
          ),
        ],
        if (state == WorkerState.ready && info != null) ...[
          const SizedBox(height: 14),
          T(
            'CAPABILITIES',
            size: 10.5,
            weight: FontWeight.w700,
            color: p.muted,
            letterSpacing: 0.7,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (operation, label, missing) in _capabilities)
                _Capability(
                  label: label,
                  available: info.supportedOperations.contains(operation),
                  missing: missing,
                ),
            ],
          ),
          const SizedBox(height: 14),
          T(
            'DETAILS',
            size: 10.5,
            weight: FontWeight.w700,
            color: p.muted,
            letterSpacing: 0.7,
          ),
          const SizedBox(height: 6),
          _Detail(
            info.isNative ? 'Built with Python' : 'Runtime Python',
            info.pythonVersion,
          ),
          _Detail(
            info.isNative ? 'Runtime program' : 'Runtime interpreter',
            info.pythonExecutable,
            mono: true,
            copy: () => services.copyText(info.pythonExecutable),
          ),
          const SizedBox(height: 2),
          T(
            info.isNative
                ? 'This is ML Studio’s own runtime, a program that comes with '
                      'the app: it runs the runtime’s services (inspecting '
                      'files, datasets, evaluation). Your projects do not use '
                      'it. Each project has its own interpreter and packages, '
                      'in its Python packages, and the runtime runs a '
                      'project’s code (notebooks, training, loading files) on '
                      'that.'
                : 'This is ML Studio’s own Python: it runs the runtime’s '
                      'services (inspecting files, datasets, evaluation). Your '
                      'projects do not use it. Each project has its own '
                      'interpreter and packages, in its Python packages, and '
                      'the runtime runs a project’s code (notebooks, training, '
                      'loading files) on that.',
            size: 11.5,
            color: p.muted,
            maxLines: 5,
          ),
          const SizedBox(height: 6),
          _Detail('Worker version', info.workerVersion),
          _Detail(
            'Frameworks',
            info.frameworks.isEmpty
                ? 'none detected'
                : info.frameworks.join(', '),
          ),
          _Detail(
            'Model formats',
            info.supportedFormats.isEmpty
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
              onClick: state == WorkerState.ready ? worker.stop : null,
            ),
            Btn(
              key: const ValueKey('copy-diagnostics'),
              icon: Icons.copy_rounded,
              label: 'Copy diagnostics',
              outlined: true,
              onClick: () =>
                  unawaited(services.copyText(runtimeDiagnostics(worker))),
            ),
            Btn(
              icon: Icons.description_outlined,
              label: 'Show log file',
              outlined: true,
              onClick: () => services.commands.run(Cmd.showLogFile),
            ),
          ],
        ),
      ],
    );
  }
}

class _Capability extends StatelessWidget {
  const _Capability({
    required this.label,
    required this.available,
    required this.missing,
  });

  final String label;
  final bool available;

  /// Why it is not available.
  final String missing;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = available ? p.ok : p.muted;
    return Tooltip(
      message: available ? '$label works' : '$label is off: $missing',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              available
                  ? Icons.check_circle_rounded
                  : Icons.remove_circle_outline_rounded,
              size: 13,
              color: color,
            ),
            const SizedBox(width: 6),
            T(label, size: 12, color: available ? p.text : p.muted),
            if (!available) ...[
              const SizedBox(width: 6),
              T(missing, size: 11, color: p.muted),
            ],
          ],
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value, {this.mono = false, this.copy});

  final String label;
  final String value;
  final bool mono;
  final VoidCallback? copy;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 120, child: T(label, size: 12, color: p.muted)),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: mono ? 11.5 : 12.5,
                fontFamily: mono ? kMonoFontFamily : null,
                color: p.text,
              ),
            ),
          ),
          if (copy != null)
            IconBtn(
              icon: Icons.copy_rounded,
              tooltip: 'Copy',
              size: 22,
              iconSize: 13,
              onClick: copy,
            ),
        ],
      ),
    );
  }
}

/// Where data is kept, and the files to look at when something goes wrong.
class _StorageCard extends StatelessWidget {
  const _StorageCard();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    final data = services.dataDirectory;
    return SettingsCard(
      title: 'Storage',
      children: [
        T(
          'A project is its folder: its models, dataset mounts, runs and '
          'registry are files in it, and nothing hidden is added. The app '
          'keeps which projects it has opened, what you approved for each, '
          'its layout choices, these settings and its log.',
          size: 12,
          color: p.muted,
          maxLines: 5,
        ),
        const SizedBox(height: 12),
        if (data != null) _Detail('App data', data.path, mono: true),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              icon: Icons.folder_open_outlined,
              label: 'Show data folder',
              onClick: data == null
                  ? null
                  : () => services.commands.run(Cmd.showDataFolder),
            ),
            Btn(
              icon: Icons.description_outlined,
              label: 'Show log file',
              outlined: true,
              onClick: () => services.commands.run(Cmd.showLogFile),
            ),
          ],
        ),
      ],
    );
  }
}
