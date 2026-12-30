import 'dart:typed_data';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../media/media_models.dart';
import 'detection_settings.dart';
import 'detection_view.dart';
import 'frame_size.dart';
import 'playground_controller.dart';
import 'playground_widgets.dart';

/// A centred picture, a title, a sentence and optional buttons.
class StateMessage extends StatelessWidget {
  const StateMessage({
    super.key,
    required this.kind,
    required this.title,
    required this.message,
    this.reference,
    this.actions = const [],
  });

  final IllustrationKind kind;
  final String title;
  final String message;

  /// Diagnostic id, shown so the user can quote it.
  final String? reference;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Illustration(kind, size: 104),
              const SizedBox(height: 10),
              T(
                title,
                size: 14.5,
                weight: FontWeight.w600,
                align: TextAlign.center,
              ),
              const SizedBox(height: 6),
              T(
                message,
                size: 12.5,
                color: p.muted,
                align: TextAlign.center,
                maxLines: 6,
              ),
              if (reference != null) ...[
                const SizedBox(height: 6),
                MonoText('ref $reference', size: 11, color: p.muted),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything shown for one finished run, plus running, empty and error states.
class ResultsPanel extends StatelessWidget {
  const ResultsPanel({
    super.key,
    required this.controller,
    required this.onOpenSettings,
    this.onOpenMedia,
  });

  final PlaygroundController controller;
  final VoidCallback? onOpenSettings;
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.running) {
      return StateMessage(
        kind: IllustrationKind.working,
        title: 'Running…',
        message:
            'Running ${c.mode.label.toLowerCase()} on '
            '${shortProvider(c.provider.isEmpty ? 'CPU' : c.provider)}. '
            'Cancel stops waiting; the answer is discarded.',
        actions: [
          Btn(label: 'Cancel', danger: true, outlined: true, onClick: c.cancel),
        ],
      );
    }
    if (c.error case final error?) {
      return StateMessage(
        kind: IllustrationKind.error,
        title: 'The run failed',
        message: error.message,
        reference: error.diagnosticId,
        actions: [
          if (error.code == ErrorCode.workerDisconnected ||
              error.code == ErrorCode.dependencyMissing)
            if (onOpenSettings != null)
              Btn(label: 'Open Settings', onClick: onOpenSettings),
        ],
      );
    }
    final result = c.result;
    // Results belong to the mode that made them; another mode's would mislead.
    final stale = c.resultMode != null && c.resultMode != c.mode;
    if (result == null || stale) {
      final blocker = c.runBlocker;
      return StateMessage(
        kind: IllustrationKind.empty,
        title: c.notice ?? 'No results yet',
        message: stale
            ? 'The last run was in ${c.resultMode!.label} mode. '
                  '${blocker == null ? 'Press Run (${modifierKeyLabel()})' : 'Set up the input on the left, then press Run'} to see ${c.mode.label} results.'
            : blocker == null
            ? 'Press Run (${modifierKeyLabel()}) to try the model.'
            : 'Set up the input on the left, then press Run '
                  '(${modifierKeyLabel()}).',
      );
    }
    final image = c.imageFor(result);
    final predictions = result.predictions;
    final details = _Details(
      // Without a ranked answer the tensors are the answer.
      key: ObjectKey(result),
      result: result,
      openAtStart: predictions.isEmpty && result.tokens == null,
    );
    return ListView(
      key: const ValueKey('results-list'),
      padding: const EdgeInsets.all(14),
      children: [
        if (c.notice != null) NoteBox(c.notice!),
        if (image != null && onOpenMedia != null)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Btn(
                key: const ValueKey('open-in-viewer'),
                label: 'Open in viewer',
                icon: Icons.zoom_in_rounded,
                outlined: true,
                onClick: () => onOpenMedia!(c.viewerSet(result)!),
              ),
            ),
          ),
        _TimingsRow(timings: result.timings, provider: result.provider),
        for (final prediction in predictions)
          if (prediction.isDetection && image != null)
            _DetectionHero(
              image: image,
              prediction: c.detection.shown(prediction),
              settings: c.detection,
              candidates: prediction,
            )
          else if (prediction.isDetection)
            _PredictionCard(
              prediction: c.detection.shown(prediction),
              settings: c.detection,
              candidates: prediction,
            )
          else
            _PredictionCard(prediction: prediction),
        if (result.tokens case final tokens?) _TokensCard(tokens: tokens),
        for (final note in result.notes) NoteBox(note),
        details,
      ],
    );
  }
}

/// The picture with its boxes beside the list of what was found; stacked when
/// the panel is narrow.
class _DetectionHero extends StatelessWidget {
  const _DetectionHero({
    required this.image,
    required this.prediction,
    required this.settings,
    required this.candidates,
  });

  final Uint8List image;

  /// The boxes chosen by [settings].
  final Prediction prediction;
  final DetectionSettings settings;

  /// Everything the worker sent, to say what the threshold hides.
  final Prediction candidates;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final picture = PanelCard(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: Center(
            child: DetectionView(
              jpeg: image,
              boxes: prediction.boxes,
              aspectRatio: prediction.aspectRatio,
              showScores: settings.showScores,
              showLabels: settings.showLabels,
              lineWidth: settings.lineWidth,
            ),
          ),
        ),
      );
      final list = _PredictionCard(
        prediction: prediction,
        settings: settings,
        candidates: candidates,
      );
      if (size.maxWidth < 760) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [picture, list],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: picture),
          const SizedBox(width: 12),
          SizedBox(width: 250, child: list),
        ],
      );
    },
  );
}

/// What was fed in and every output tensor, out of the way unless they are the
/// answer.
class _Details extends StatelessWidget {
  const _Details({super.key, required this.result, required this.openAtStart});

  final InferenceResult result;
  final bool openAtStart;

  @override
  Widget build(BuildContext context) {
    final count = result.outputs.length;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: FoldSection(
        'DETAILS',
        summary: 'inputs fed · $count output tensor${count == 1 ? '' : 's'}',
        openAtStart: openAtStart,
        children: [
          if (result.inputs.isNotEmpty) _InputsFed(inputs: result.inputs),
          if (result.outputs.isEmpty)
            T(
              'The model returned no outputs.',
              size: 12,
              color: context.pal.muted,
            ),
          for (final output in result.outputs) OutputTensorCard(tensor: output),
        ],
      ),
    );
  }
}

class _TimingsRow extends StatelessWidget {
  const _TimingsRow({required this.timings, required this.provider});

  final Timings timings;
  final String provider;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          MonoText(
            fmtMs(timings.total),
            size: 15,
            weight: FontWeight.w600,
            color: p.accent,
          ),
          T(
            'preprocess ${fmtMs(timings.preprocess)} · '
            'inference ${fmtMs(timings.inference)} · '
            'postprocess ${fmtMs(timings.postprocess)}',
            size: 11.5,
            color: p.muted,
          ),
          if (provider.isNotEmpty)
            T('on ${shortProvider(provider)}', size: 11.5, color: p.muted),
        ],
      ),
    );
  }
}

class _InputsFed extends StatelessWidget {
  const _InputsFed({required this.inputs});

  final List<FedTensor> inputs;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T('Inputs fed', size: 11, color: p.muted),
          const SizedBox(height: 6),
          for (final i in inputs)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  Flexible(child: MonoText(i.name, size: 12)),
                  const SizedBox(width: 8),
                  MonoText(i.dtype, size: 11.5, color: p.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: MonoText(
                      fmtShape(i.shape),
                      size: 11.5,
                      color: p.muted,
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

class _PredictionCard extends StatelessWidget {
  const _PredictionCard({
    required this.prediction,
    this.settings,
    this.candidates,
  });

  final Prediction prediction;

  /// For a detection: what chose the boxes, and every box before it did.
  final DetectionSettings? settings;
  final Prediction? candidates;

  /// Why the list is empty, and what to change.
  String _nothingShown() {
    final s = settings, all = candidates;
    if (s == null || all == null) return 'Nothing detected.';
    final best = s.bestHidden(all);
    return best == null
        ? 'Nothing detected.'
        : 'Nothing above ${(s.confidence * 100).round()}%. The best box scored '
              '${(best * 100).round()}%: lower the confidence threshold to '
              'see it.';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              T(
                prediction.isDetection ? 'Detections' : 'Top results',
                size: 12.5,
                weight: FontWeight.w600,
              ),
              MonoText(prediction.output, size: 11.5, color: p.muted),
              if (prediction.softmaxApplied)
                Tooltip(
                  message:
                      'The output was not already probabilities, so softmax '
                      'was applied to rank it.',
                  child: StatusPill(label: 'softmax applied', color: p.warn),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (prediction.isDetection) ...[
            if (prediction.boxes.isEmpty)
              T(_nothingShown(), size: 12, color: p.muted, maxLines: 3),
            for (final box in prediction.boxes)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      color: DetectionBoxPainter.colorOf(box.index),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: T(box.label, size: 12)),
                    MonoText('${(box.score * 100).round()}%', size: 12),
                  ],
                ),
              ),
          ] else if (prediction.topK.isEmpty)
            T('No ranked classes.', size: 12, color: p.muted)
          else
            TopKList(prediction: prediction),
        ],
      ),
    );
  }
}

class _TokensCard extends StatelessWidget {
  const _TokensCard({required this.tokens});

  final TokenInfo tokens;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final count = tokens.ids.length > tokens.tokens.length
        ? tokens.ids.length
        : tokens.tokens.length;
    const shown = 200;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const T('Tokens', size: 12.5, weight: FontWeight.w600),
              const SizedBox(width: 8),
              T('$count', size: 11.5, color: p.muted),
              const Spacer(),
              if (tokens.truncated)
                StatusPill(label: 'truncated to max length', color: p.warn),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (var i = 0; i < count && i < shown; i++)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MonoText(
                        i < tokens.tokens.length ? tokens.tokens[i] : '?',
                        size: 11.5,
                      ),
                      if (i < tokens.ids.length) ...[
                        const SizedBox(width: 6),
                        MonoText(
                          '${tokens.ids[i]}',
                          size: 10.5,
                          color: p.muted,
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          if (count > shown)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: T(
                'Showing the first $shown of $count tokens.',
                size: 11.5,
                color: p.muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// One output tensor: shape, statistics and the first values.
class OutputTensorCard extends StatelessWidget {
  const OutputTensorCard({super.key, required this.tensor});

  final OutputTensor tensor;

  /// Non-finite values use the contract's encoding: "nan", "inf", "-inf".
  String _copyText() => jsonEncode([
    for (final v in tensor.firstValues)
      v is double && !v.isFinite
          ? (v.isNaN ? 'nan' : (v < 0 ? '-inf' : 'inf'))
          : v,
  ]);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final stats = tensor.stats;
    final total = tensor.shape.every((d) => d is int)
        ? tensor.shape.fold<int>(1, (a, d) => a * (d! as int))
        : null;
    Widget stat(String label, String value) => SizedBox(
      width: 92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(label, size: 10.5, color: p.muted),
          MonoText(value, size: 12),
        ],
      ),
    );
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: MonoText(
                  tensor.name,
                  size: 12.5,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: tensor.dtype, color: p.accent),
              const SizedBox(width: 6),
              Flexible(
                child: MonoText(
                  fmtShape(tensor.shape),
                  size: 11.5,
                  color: p.muted,
                ),
              ),
              const Spacer(),
              if (stats != null)
                Tooltip(
                  message: stats.exact
                      ? 'Statistics cover every element returned.'
                      : 'Statistics cover only the first part of this tensor.',
                  child: StatusPill(
                    label: stats.exact ? 'EXACT' : 'PARTIAL',
                    color: stats.exact ? p.ok : p.warn,
                  ),
                )
              else
                StatusPill(label: 'NO STATISTICS', color: p.muted),
            ],
          ),
          if (stats != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                stat('min', fmtNum(stats.min)),
                stat('max', fmtNum(stats.max)),
                stat('mean', fmtNum(stats.mean)),
                stat('std', fmtNum(stats.std)),
                stat('NaN', '${stats.nanCount}'),
                stat('Inf', '${stats.infCount}'),
              ],
            ),
          ],
          if (tensor.firstValues.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: T(
                    tensor.valuesTruncated ||
                            (total != null && total > tensor.firstValues.length)
                        ? 'First ${tensor.firstValues.length} values'
                              '${total != null ? ' of $total' : ''}'
                        : 'Values',
                    size: 11,
                    color: p.muted,
                  ),
                ),
                Btn(
                  label: 'Copy values',
                  icon: Icons.content_copy_rounded,
                  height: 24,
                  outlined: true,
                  onClick: () => AppServices.of(context).copyText(_copyText()),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: p.border, width: 1),
              ),
              child: SelectableText(
                tensor.firstValues.map(fmtValue).join(',  '),
                style: TextStyle(
                  fontFamily: kMonoFontFamily,
                  fontSize: 11.5,
                  color: p.text,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Camera mode's right side: the live preview and predictions.
class CameraResultsPanel extends StatelessWidget {
  const CameraResultsPanel({
    super.key,
    required this.controller,
    required this.onOpenSettings,
  });

  final PlaygroundController controller;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = controller;
    final list = c.cameras;
    if (c.listingCameras && list == null) {
      return const StateMessage(
        kind: IllustrationKind.working,
        title: 'Looking for cameras…',
        message: 'The worker is listing the cameras it can open.',
      );
    }
    if (c.cameraError case final error?) {
      return StateMessage(
        kind: IllustrationKind.error,
        title: 'The camera could not be used',
        message: error.message,
        reference: error.diagnosticId,
        actions: [
          if (c.cameraStatus == CameraStatus.idle)
            Btn(label: 'Look again', onClick: c.loadCameras),
          if (onOpenSettings != null &&
              (error.code == ErrorCode.workerDisconnected ||
                  error.code == ErrorCode.dependencyMissing))
            Btn(
              label: 'Open Settings',
              outlined: true,
              onClick: onOpenSettings,
            ),
        ],
      );
    }
    if (list != null && (list.problem.isNotEmpty || list.cameras.isEmpty)) {
      return StateMessage(
        kind: IllustrationKind.warning,
        title: 'No camera can be used',
        message: list.problem.isNotEmpty
            ? list.problem
            : 'The worker did not find a camera.',
        actions: [
          Btn(label: 'Look again', onClick: c.loadCameras),
          if (onOpenSettings != null)
            Btn(
              label: 'Open Settings',
              outlined: true,
              onClick: onOpenSettings,
            ),
        ],
      );
    }
    return ValueListenableBuilder<CameraLive>(
      valueListenable: c.live,
      builder: (context, live, _) {
        final streaming = c.cameraStatus == CameraStatus.streaming;
        if (!streaming && live.jpeg == null) {
          return StateMessage(
            kind: IllustrationKind.empty,
            title: 'The camera is off',
            message:
                'Frames stay on this computer and are not saved. Nothing '
                'starts until you press Start camera.',
            actions: [
              Btn(
                label: 'Start camera',
                icon: Icons.videocam_rounded,
                primary: true,
                onClick: c.cameraBlocker == null ? c.startCamera : null,
              ),
            ],
          );
        }
        final aspect = live.jpeg == null
            ? 4 / 3
            : frameAspect(live.jpeg!) ??
                  live.predictions
                      .where((x) => x.isDetection)
                      .firstOrNull
                      ?.aspectRatio ??
                  4 / 3;
        final results = [
          if (live.timings case final t?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: T(
                'preprocess ${fmtMs(t.preprocess)} · '
                'inference ${fmtMs(t.inference)} · '
                'postprocess ${fmtMs(t.postprocess)}',
                size: 11.5,
                color: p.muted,
                maxLines: 2,
              ),
            ),
          if (live.frameError != null)
            NoteBox(
              'A frame failed: ${live.frameError}',
              kind: NoteKind.warning,
            ),
          if (live.predictions.isEmpty && live.jpeg != null)
            T('Nothing recognised in this frame.', size: 12, color: p.muted),
          for (final prediction in live.predictions)
            _PredictionCard(
              prediction: c.detection.shown(prediction),
              settings: prediction.isDetection ? c.detection : null,
              candidates: prediction.isDetection ? prediction : null,
            ),
        ];
        return Padding(
          padding: const EdgeInsets.all(14),
          child: LayoutBuilder(
            builder: (context, size) {
              final video = _LiveVideo(
                live: live,
                streaming: streaming,
                settings: c.detection,
              );
              // Wide and short: results go beside the picture. Otherwise the
              // picture takes the full width and the results sit under it.
              final stacked = size.maxWidth / aspect <= size.maxHeight - 170;
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(aspectRatio: aspect, child: video),
                    const SizedBox(height: 12),
                    Expanded(child: ListView(children: results)),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Center(
                      child: AspectRatio(aspectRatio: aspect, child: video),
                    ),
                  ),
                  const SizedBox(width: 14),
                  SizedBox(width: 300, child: ListView(children: results)),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// The live frame, filling the space it is given, with boxes drawn over it, the
/// top class captioned on it and the live numbers floating in a corner.
class _LiveVideo extends StatelessWidget {
  const _LiveVideo({
    required this.live,
    required this.streaming,
    required this.settings,
  });

  final CameraLive live;
  final bool streaming;
  final DetectionSettings settings;

  Widget _chip(String text, {Color? dot}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.62),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot != null) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
        ],
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final jpeg = live.jpeg;
    final found = live.predictions.where((x) => x.isDetection).firstOrNull;
    final detection = found == null ? null : settings.shown(found);
    final ranked = live.predictions
        .where((x) => !x.isDetection && x.topK.isNotEmpty)
        .firstOrNull
        ?.topK
        .first;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B0D10),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: jpeg == null
          ? Center(
              child: T(
                'Waiting for the first frame…',
                size: 12.5,
                color: Colors.white70,
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                if (detection != null)
                  DetectionView(
                    jpeg: jpeg,
                    boxes: detection.boxes,
                    aspectRatio: frameAspect(jpeg) ?? detection.aspectRatio,
                    showScores: settings.showScores,
                    showLabels: settings.showLabels,
                    lineWidth: settings.lineWidth,
                    imageKey: const ValueKey('camera-frame'),
                  )
                else
                  Image.memory(
                    jpeg,
                    key: const ValueKey('camera-frame'),
                    gaplessPlayback: true,
                    fit: BoxFit.fill,
                  ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: Wrap(
                    spacing: 6,
                    children: [
                      _chip(
                        streaming ? 'LIVE' : 'STOPPED',
                        dot: streaming ? const Color(0xFF3DDC84) : Colors.grey,
                      ),
                      if (live.fps != null)
                        _chip('${live.fps!.toStringAsFixed(1)} fps'),
                      if (live.latencyMs != null) _chip(fmtMs(live.latencyMs)),
                    ],
                  ),
                ),
                if (ranked != null)
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.66),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${ranked.label ?? 'class ${ranked.index}'}  '
                        '${(ranked.score * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
