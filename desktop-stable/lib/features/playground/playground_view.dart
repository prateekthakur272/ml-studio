import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'history_strip.dart';
import 'input_panels.dart';
import 'playground_controller.dart';
import 'playground_files.dart';
import 'playground_options.dart';
import 'playground_widgets.dart';
import 'results_panel.dart';

IconData _modeIcon(PlaygroundMode m) => switch (m) {
  PlaygroundMode.image => Icons.image_outlined,
  PlaygroundMode.camera => Icons.videocam_outlined,
  PlaygroundMode.text => Icons.notes_rounded,
  PlaygroundMode.tensors => Icons.data_array_rounded,
};

/// The Playground tab: inputs on the left, results on the right, history
/// below. Everything runs on the local worker, started only by the user.
class PlaygroundView extends StatefulWidget {
  const PlaygroundView({
    super.key,
    required this.controller,
    this.pickers = const PlaygroundPickers(),
    this.onOpenSettings,
  });

  final PlaygroundController controller;
  final PlaygroundPickers pickers;

  /// Opens Settings, where the worker is started and checked.
  final VoidCallback? onOpenSettings;

  @override
  State<PlaygroundView> createState() => _PlaygroundViewState();
}

class _PlaygroundViewState extends State<PlaygroundView> {
  PlaygroundController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (c.signature == null && !c.loading && c.loadError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) c.load();
      });
    }
  }

  void _runShortcut() {
    if (c.mode == PlaygroundMode.camera) {
      if (c.cameraStatus == CameraStatus.streaming) c.stopCamera();
      return;
    }
    if (!c.running) c.run();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true):
            _runShortcut,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _runShortcut,
      },
      child: Focus(
        autofocus: true,
        child: Container(
          color: p.bg,
          child: ListenableBuilder(
            listenable: c,
            builder: (context, _) {
              if (c.signature == null) return _unloaded(context);
              return _loaded(context);
            },
          ),
        ),
      ),
    );
  }

  Widget _unloaded(BuildContext context) {
    final p = context.pal;
    final error = c.loadError;
    if (error == null) {
      return Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
        ),
      );
    }
    final (kind, title) = switch (error.code) {
      ErrorCode.workerDisconnected => (
        IllustrationKind.offline,
        'The Python worker is not running',
      ),
      ErrorCode.dependencyMissing => (
        IllustrationKind.warning,
        'The worker cannot run models yet',
      ),
      _ => (IllustrationKind.error, 'This model could not be opened'),
    };
    final needsSettings =
        error.code == ErrorCode.workerDisconnected ||
        error.code == ErrorCode.dependencyMissing;
    return StateMessage(
      kind: kind,
      title: title,
      message: error.message,
      reference: error.diagnosticId,
      actions: [
        if (needsSettings && widget.onOpenSettings != null)
          Btn(
            label: 'Open Settings',
            primary: true,
            onClick: widget.onOpenSettings,
          ),
        Btn(
          label: 'Retry',
          outlined: needsSettings,
          primary: !needsSettings,
          icon: Icons.refresh_rounded,
          onClick: c.load,
        ),
      ],
    );
  }

  Widget _loaded(BuildContext context) {
    final p = context.pal;
    final s = c.signature!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DrawBottomBorder(
          color: p.border,
          child: Container(
            height: 38,
            color: p.panel,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  Icons.play_circle_outline_rounded,
                  size: 16,
                  color: p.accent,
                ),
                const SizedBox(width: 8),
                const T('Playground', size: 12.5, weight: FontWeight.w600),
                const SizedBox(width: 10),
                Flexible(
                  child: MonoText(c.modelName, size: 12, color: p.muted),
                ),
                const SizedBox(width: 10),
                StatusPill(
                  label:
                      '${s.inputs.length} input${s.inputs.length == 1 ? '' : 's'}'
                      ' → ${s.outputs.length} output${s.outputs.length == 1 ? '' : 's'}',
                  color: p.muted,
                ),
                const Spacer(),
                Segmented<PlaygroundMode>(
                  value: c.mode,
                  onChanged: c.setMode,
                  items: [
                    for (final m in PlaygroundMode.values)
                      SegmentItem(
                        m,
                        m.label,
                        icon: _modeIcon(m),
                        disabledReason: c.unavailableReason(m),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (s.warnings.isNotEmpty || _disabledNotes().isNotEmpty)
          DrawBottomBorder(
            color: p.border,
            child: Container(
              color: p.sidebar,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s.warnings.isNotEmpty)
                    NoteBox(s.warnings.join('\n'), kind: NoteKind.warning),
                  if (_disabledNotes().isNotEmpty)
                    NoteBox(
                      _disabledNotes().join('\n'),
                      icon: Icons.block_rounded,
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, size) {
              final left = (size.maxWidth * 0.38).clamp(300.0, 420.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: left,
                    child: DrawRightBorder(
                      color: p.border,
                      child: Container(
                        color: p.sidebar,
                        child: _inputSide(context),
                      ),
                    ),
                  ),
                  Expanded(
                    child: c.mode == PlaygroundMode.camera
                        ? CameraResultsPanel(
                            controller: c,
                            onOpenSettings: widget.onOpenSettings,
                          )
                        : ResultsPanel(
                            controller: c,
                            onOpenSettings: widget.onOpenSettings,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
        HistoryStrip(controller: c),
      ],
    );
  }

  /// One plain sentence per mode that cannot be used.
  List<String> _disabledNotes() => [
    for (final m in PlaygroundMode.values)
      if (c.unavailableReason(m) case final reason?) '${m.label}: $reason',
  ];

  Widget _action(String? blocker, bool camera, bool streaming) {
    if (camera) {
      return Btn(
        label: streaming ? 'Stop camera' : 'Start camera',
        icon: streaming ? Icons.stop_rounded : Icons.videocam_rounded,
        primary: true,
        danger: streaming,
        onClick: streaming
            ? c.stopCamera
            : (blocker == null ? c.startCamera : null),
      );
    }
    if (c.running) {
      return Btn(
        label: 'Cancel',
        icon: Icons.close_rounded,
        primary: true,
        danger: true,
        onClick: c.cancel,
      );
    }
    return Btn(
      label: 'Run',
      icon: Icons.play_arrow_rounded,
      primary: true,
      onClick: blocker == null ? c.run : null,
    );
  }

  Widget _inputSide(BuildContext context) {
    final p = context.pal;
    final s = c.signature!;
    final panel = switch (c.mode) {
      PlaygroundMode.image => ImageInputPanel(
        controller: c,
        pickers: widget.pickers,
      ),
      PlaygroundMode.camera => CameraInputPanel(
        controller: c,
        pickers: widget.pickers,
      ),
      PlaygroundMode.text => TextInputPanel(
        controller: c,
        pickers: widget.pickers,
      ),
      PlaygroundMode.tensors => TensorsInputPanel(controller: c),
    };
    final camera = c.mode == PlaygroundMode.camera;
    final streaming = c.cameraStatus == CameraStatus.streaming;
    final blocker = c.runBlocker;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: ValueKey('inputs-${c.mode.name}'),
            padding: const EdgeInsets.only(bottom: 12),
            children: [panel],
          ),
        ),
        DrawTopBorder(
          color: p.border,
          child: Container(
            color: p.panel,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Labeled(
                        'Execution provider',
                        DropdownField<String>(
                          key: const ValueKey('provider'),
                          value: s.providers.contains(c.provider)
                              ? c.provider
                              : '',
                          items: s.providers.isEmpty
                              ? const [('', 'CPU')]
                              : [
                                  for (final name in s.providers)
                                    (name, shortProvider(name)),
                                ],
                          onChanged: streaming || c.running
                              ? null
                              : c.setProvider,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _action(blocker, camera, streaming),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                T(
                  streaming
                      ? 'The camera is on. Stop releases it.'
                      : c.running
                      ? 'Running… Cancel stops waiting.'
                      : blocker ??
                            (camera
                                ? 'Nothing starts until you press Start camera.'
                                : '${modifierKeyLabel()} also runs.'),
                  size: 11.5,
                  color: blocker != null && !streaming ? p.warn : p.muted,
                  maxLines: 3,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
