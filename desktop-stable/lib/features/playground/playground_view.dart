import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'benchmark_view.dart';
import 'compare_view.dart';
import 'history_strip.dart';
import '../media/media_models.dart';
import 'input_kind_picker.dart';
import 'input_panels.dart';
import 'model_tool.dart';
import 'playground_controller.dart';
import 'playground_files.dart';
import 'playground_options.dart';
import 'playground_widgets.dart';
import 'results_panel.dart';

/// One panel of a model's input tools (see [ModelTool]): inputs on the left, results on the right; the Playground also
/// has its history below. Everything runs on the local worker, started only by the user.
class PlaygroundView extends StatefulWidget {
  const PlaygroundView({
    super.key,
    required this.controller,
    this.tool = ModelTool.playground,
    this.pickers = const PlaygroundPickers(),
    this.onOpenSettings,
    this.onOpenMedia,
  });

  final PlaygroundController controller;

  /// Which panel this is.
  final ModelTool tool;
  final PlaygroundPickers pickers;

  /// Opens Settings, where the worker is started and checked.
  final VoidCallback? onOpenSettings;

  /// Opens a picture in the viewer (the Playground's input, with what the model found on it).
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  State<PlaygroundView> createState() => _PlaygroundViewState();
}

class _PlaygroundViewState extends State<PlaygroundView> {
  PlaygroundController get c => widget.controller;
  ModelTool get _tab => widget.tool;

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
    if (_tab == ModelTool.benchmark) {
      c.benchmark.running ? null : c.benchmark.start();
      return;
    }
    if (_tab == ModelTool.compare) {
      c.compare.running ? null : c.compare.start();
      return;
    }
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
            listenable: Listenable.merge([c, c.benchmark, c.compare]),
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
            height: 34,
            color: p.panel,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(_tab.icon, size: 15, color: p.accent),
                const SizedBox(width: 6),
                T(_tab.label, size: 12.5, weight: FontWeight.w600),
                const SizedBox(width: 8),
                Flexible(
                  child: MonoText(c.modelName, size: 12, color: p.muted),
                ),
                const SizedBox(width: 8),
                T(
                  '${s.inputs.length} in → ${s.outputs.length} out',
                  size: 11,
                  color: p.muted,
                ),
              ],
            ),
          ),
        ),
        if (s.warnings.isNotEmpty)
          DrawBottomBorder(
            color: p.border,
            child: Container(
              color: p.sidebar,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: NoteBox(s.warnings.join('\n'), kind: NoteKind.warning),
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
                    child: _tab == ModelTool.benchmark
                        ? BenchmarkResults(controller: c)
                        : _tab == ModelTool.compare
                        ? CompareResults(controller: c)
                        : c.mode == PlaygroundMode.camera
                        ? CameraResultsPanel(
                            controller: c,
                            onOpenSettings: widget.onOpenSettings,
                          )
                        : ResultsPanel(
                            controller: c,
                            onOpenSettings: widget.onOpenSettings,
                            onOpenMedia: widget.onOpenMedia,
                          ),
                  ),
                ],
              );
            },
          ),
        ),
        if (_tab == ModelTool.playground) HistoryStrip(controller: c),
      ],
    );
  }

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
    final bench = _tab == ModelTool.benchmark;
    final compare = _tab == ModelTool.compare;
    final camera = c.mode == PlaygroundMode.camera;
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _runBar(context, _tab),
        Expanded(
          child: ListView(
            key: ValueKey('inputs-${_tab.name}-${c.mode.name}'),
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              if (bench) BenchmarkSettings(controller: c),
              if (compare) CompareSettings(controller: c),
              InputKindPicker(controller: c, tool: _tab),
              if ((bench || compare) && camera)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: NoteBox(
                    'A camera stream cannot be ${bench ? 'benchmarked' : 'compared'}. '
                    'Choose Vision, Text or Tensors above.',
                  ),
                )
              else
                panel,
            ],
          ),
        ),
      ],
    );
  }

  /// What starts the work, at the top of the input pane like a run
  /// configuration: the provider (or the benchmark's) and the button.
  Widget _runBar(BuildContext context, ModelTool tab) {
    final bench = tab == ModelTool.benchmark;
    final compare = tab == ModelTool.compare;
    final p = context.pal;
    final s = c.signature!;
    final camera = c.mode == PlaygroundMode.camera;
    final streaming = c.cameraStatus == CameraStatus.streaming;
    final b = c.benchmark;
    final cmp = c.compare;
    final blocker = bench
        ? b.blocker
        : compare
        ? cmp.blocker
        : c.runBlocker;
    final busy = bench
        ? b.running
        : compare
        ? cmp.running
        : c.running;
    final action = bench
        ? (b.running
              ? Btn(
                  key: const ValueKey('bench-stop'),
                  label: 'Stop',
                  icon: Icons.stop_rounded,
                  primary: true,
                  danger: true,
                  onClick: b.stop,
                )
              : Btn(
                  key: const ValueKey('bench-start'),
                  label: 'Start benchmark',
                  icon: Icons.speed_rounded,
                  primary: true,
                  onClick: blocker == null ? b.start : null,
                ))
        : compare
        ? (cmp.running
              ? Btn(
                  key: const ValueKey('compare-cancel'),
                  label: 'Cancel',
                  icon: Icons.close_rounded,
                  primary: true,
                  danger: true,
                  onClick: cmp.cancel,
                )
              : Btn(
                  key: const ValueKey('compare-start'),
                  label: 'Compare',
                  icon: Icons.compare_arrows_rounded,
                  primary: true,
                  onClick: blocker == null ? cmp.start : null,
                ))
        : _action(blocker, camera, streaming);
    final hint = compare
        ? (cmp.running
              ? 'Comparing… Cancel stops waiting.'
              : blocker ?? '${modifierKeyLabel()} also compares.')
        : bench
        ? (b.running
              ? 'Measuring… Stop discards the provider being measured.'
              : blocker ?? '${modifierKeyLabel()} also starts.')
        : streaming
        ? 'The camera is on. Stop releases it.'
        : c.running
        ? 'Running… Cancel stops waiting.'
        : blocker ??
              (camera
                  ? 'Nothing starts until you press Start camera.'
                  : '${modifierKeyLabel()} also runs.');
    return DrawBottomBorder(
      color: p.border,
      child: Container(
        color: p.panel,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!bench && !compare) ...[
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
                        onChanged: streaming || busy ? null : c.setProvider,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: action,
                  ),
                ),
              ],
            ),
            T(
              hint,
              size: 11.5,
              color: blocker != null && !streaming && !busy ? p.warn : p.muted,
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }
}
