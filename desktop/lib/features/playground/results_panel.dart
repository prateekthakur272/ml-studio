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
  });

  final PlaygroundController controller;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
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
    if (result == null) {
      return StateMessage(
        kind: IllustrationKind.empty,
        title: c.notice ?? 'No results yet',
        message:
            'Set the input on the left, then press Run (${modifierKeyLabel()}).',
      );
    }
    return ListView(
      key: const ValueKey('results-list'),
      padding: const EdgeInsets.all(14),
      children: [
        if (c.notice != null) NoteBox(c.notice!),
        _TimingsRow(timings: result.timings, provider: result.provider),
        if (result.inputs.isNotEmpty) _InputsFed(inputs: result.inputs),
        for (final note in result.notes) NoteBox(note),
        for (final prediction in result.predictions)
          _PredictionCard(prediction: prediction),
        if (result.tokens case final tokens?) _TokensCard(tokens: tokens),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: T(
                  'OUTPUT TENSORS',
                  size: 10.5,
                  weight: FontWeight.w700,
                  color: p.muted,
                  letterSpacing: 0.7,
                ),
              ),
              T('${result.outputs.length}', size: 11, color: p.muted),
            ],
          ),
        ),
        if (result.outputs.isEmpty)
          T('The model returned no outputs.', size: 12, color: p.muted),
        for (final output in result.outputs) OutputTensorCard(tensor: output),
      ],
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
    Widget cell(String label, double? ms, {bool strong = false}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(label, size: 11, color: p.muted),
          const SizedBox(height: 2),
          MonoText(
            fmtMs(ms),
            size: strong ? 15 : 13,
            weight: strong ? FontWeight.w600 : FontWeight.w400,
            color: strong ? p.accent : p.text,
          ),
        ],
      ),
    );
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              cell('Preprocess', timings.preprocess),
              cell('Inference', timings.inference),
              cell('Postprocess', timings.postprocess),
              cell('Total', timings.total, strong: true),
            ],
          ),
          if (provider.isNotEmpty) ...[
            const SizedBox(height: 8),
            T('Ran on ${shortProvider(provider)}', size: 11.5, color: p.muted),
          ],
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
  const _PredictionCard({required this.prediction});

  final Prediction prediction;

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
              const T('Top results', size: 12.5, weight: FontWeight.w600),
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
          if (prediction.topK.isEmpty)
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
                    borderRadius: BorderRadius.circular(5),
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
                borderRadius: BorderRadius.circular(6),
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
                'Choose a camera and press Start camera. Frames stay on this '
                'computer and are not saved.',
          );
        }
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B0D10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child: live.jpeg == null
                      ? T(
                          'Waiting for the first frame…',
                          size: 12,
                          color: p.muted,
                        )
                      : Image.memory(
                          live.jpeg!,
                          key: const ValueKey('camera-frame'),
                          gaplessPlayback: true,
                          fit: BoxFit.contain,
                        ),
                ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width: 290,
                child: ListView(
                  children: [
                    PanelCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: _Live(
                              'Frame rate',
                              live.fps == null
                                  ? '–'
                                  : '${live.fps!.toStringAsFixed(1)} fps',
                            ),
                          ),
                          Expanded(
                            child: _Live('Latency', fmtMs(live.latencyMs)),
                          ),
                          StatusPill(
                            label: streaming ? 'LIVE' : 'STOPPED',
                            color: streaming ? p.ok : p.muted,
                            dot: true,
                          ),
                        ],
                      ),
                    ),
                    if (live.frameError != null)
                      NoteBox(
                        'A frame failed: ${live.frameError}',
                        kind: NoteKind.warning,
                      ),
                    for (final prediction in live.predictions)
                      _PredictionCard(prediction: prediction),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Live extends StatelessWidget {
  const _Live(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      T(label, size: 11, color: context.pal.muted),
      const SizedBox(height: 2),
      MonoText(value, size: 13),
    ],
  );
}
