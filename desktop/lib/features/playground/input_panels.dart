import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../models/model_list.dart' show formatBytes;
import 'detection_settings.dart';
import 'playground_controller.dart';
import 'playground_files.dart';
import 'playground_options.dart';
import 'playground_widgets.dart';

/// Top-k field shared by every mode.
class TopKField extends StatelessWidget {
  const TopKField({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) => Labeled(
    'Top results to show',
    LineField(
      key: const ValueKey('top-k'),
      width: 80,
      value: '${controller.topK}',
      onChanged: (v) {
        final n = int.tryParse(v.trim());
        if (n != null && n >= 1) controller.setTopK(n);
      },
    ),
  );
}

class _LabelsSection extends StatelessWidget {
  const _LabelsSection({
    required this.controller,
    required this.pickers,
    required this.forMode,
    required this.fallback,
  });

  final PlaygroundController controller;
  final PlaygroundPickers pickers;
  final PlaygroundMode forMode;

  /// What is used when the user chooses nothing.
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final chosen = forMode == PlaygroundMode.text
        ? controller.textOptions.labels
        : controller.imageOptions.labels;
    return PanelSection(
      'LABELS',
      children: [
        T(
          chosen != null
              ? '${chosen.name}: ${chosen.labels.length} labels'
              : fallback,
          size: 12,
          color: p.muted,
          maxLines: 3,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Btn(
              label: 'Choose labels file…',
              height: 28,
              onClick: () async {
                final path = await pickers.pickLabels();
                if (path != null) await controller.loadLabels(path, forMode);
              },
            ),
            if (chosen != null) ...[
              const SizedBox(width: 6),
              Btn(
                label: 'Clear',
                height: 28,
                outlined: true,
                onClick: () => controller.clearLabels(forMode),
              ),
            ],
          ],
        ),
        if (controller.labelsProblem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: T(problem, size: 12, color: p.err, maxLines: 3),
          ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Resize, channel order, normalisation and size: shared by image and camera.
class PreprocessingSection extends StatelessWidget {
  const PreprocessingSection({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final spec = controller.signature!.image!;
    final o = controller.imageOptions;
    final uint8 = spec.dtype == 'uint8';
    final summary = [
      '${spec.layout} · ${spec.channels} channel${spec.channels == 1 ? '' : 's'}',
      o.resize.label,
      o.bgr ? 'BGR' : 'RGB',
      if (!uint8) o.norm.label,
    ].join(' · ');
    return FoldSection(
      'PREPROCESSING',
      summary: summary,
      // Sizes the model does not fix have to be given, so show them.
      openAtStart: spec.height == null || spec.width == null,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusPill(label: 'Layout ${spec.layout}', color: p.accent),
              StatusPill(label: '${spec.channels} channel(s)', color: p.muted),
              StatusPill(label: spec.dtype, color: p.muted),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Labeled(
                'Height',
                LineField(
                  key: const ValueKey('image-height'),
                  value: o.height,
                  hint: spec.height == null ? 'required' : '${spec.height}',
                  onChanged: (v) => controller.edit(() => o.height = v),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Labeled(
                'Width',
                LineField(
                  key: const ValueKey('image-width'),
                  value: o.width,
                  hint: spec.width == null ? 'required' : '${spec.width}',
                  onChanged: (v) => controller.edit(() => o.width = v),
                ),
              ),
            ),
          ],
        ),
        if (spec.dynamicSize)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: T(
              'This model accepts any size: enter the height and width to use.',
              size: 11.5,
              color: p.warn,
              maxLines: 3,
            ),
          ),
        Labeled(
          'Resize',
          DropdownField<ResizeMode>(
            value: o.resize,
            items: [for (final m in ResizeMode.values) (m, m.label)],
            onChanged: (v) => controller.edit(() => o.resize = v),
          ),
        ),
        Labeled(
          'Channel order',
          Segmented<bool>(
            compact: true,
            value: o.bgr,
            items: const [SegmentItem(false, 'RGB'), SegmentItem(true, 'BGR')],
            onChanged: (v) => controller.edit(() => o.bgr = v),
          ),
        ),
        CheckRow(
          label: spec.channels == 1
              ? 'Grayscale (this model has one channel)'
              : 'Convert to grayscale',
          value: spec.channels == 1 || o.grayscale,
          onChanged: spec.channels == 1
              ? null
              : (v) => controller.edit(() => o.grayscale = v),
        ),
        if (uint8)
          const NoteBox(
            'This model takes uint8 input: pixels are sent as 0 to 255 without '
            'normalisation.',
          )
        else ...[
          Labeled(
            'Normalisation',
            DropdownField<NormPreset>(
              value: o.norm,
              items: [for (final m in NormPreset.values) (m, m.label)],
              onChanged: (v) => controller.edit(() => o.norm = v),
            ),
          ),
          if (o.norm == NormPreset.custom) ...[
            Labeled(
              'Scale (multiplies pixels before mean and std)',
              LineField(
                key: const ValueKey('norm-scale'),
                value: o.scale,
                mono: true,
                onChanged: (v) => controller.edit(() => o.scale = v),
              ),
            ),
            Labeled(
              'Mean (one number, or one per channel)',
              LineField(
                key: const ValueKey('norm-mean'),
                value: o.mean,
                mono: true,
                onChanged: (v) => controller.edit(() => o.mean = v),
              ),
            ),
            Labeled(
              'Std (one number, or one per channel)',
              LineField(
                key: const ValueKey('norm-std'),
                value: o.std,
                mono: true,
                onChanged: (v) => controller.edit(() => o.std = v),
              ),
            ),
          ],
        ],
        if (controller.imageExtraInputs.isNotEmpty)
          T(
            'Other inputs (${controller.imageExtraInputs.join(', ')}) are '
            'filled with zeros.',
            size: 11.5,
            color: p.muted,
            maxLines: 3,
          ),
      ],
    );
  }
}

/// How to read the outputs, for image and camera modes.
class OutputSection extends StatelessWidget {
  const OutputSection({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final o = controller.imageOptions;
    Widget choice<V>(
      String label,
      V value,
      List<(V, String)> items,
      void Function(V) set,
    ) => Labeled(
      label,
      DropdownField<V>(
        value: value,
        items: items,
        onChanged: (v) => controller.edit(() => set(v)),
      ),
    );
    return PanelSection(
      'OUTPUT',
      children: [
        choice('Read as', o.output, [
          for (final k in OutputKind.values) (k, k.label),
        ], (v) => o.output = v),
        if (o.output == OutputKind.detection) ...[
          choice('Output layout', o.boxLayout, [
            for (final l in BoxLayout.values) (l, l.label),
          ], (v) => o.boxLayout = v),
          choice('Box values', o.boxFormat, [
            for (final f in BoxFormat.values) (f, f.label),
          ], (v) => o.boxFormat = v),
        ],
      ],
    );
  }
}

/// Which boxes a detector shows and how they look. Everything here applies at
/// once, to the picture on screen and to each new camera frame.
class DetectionSection extends StatelessWidget {
  const DetectionSection({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    if (!controller.hasDetections) return const SizedBox.shrink();
    final p = context.pal;
    final d = controller.detection;
    final choices = controller.classChoices;
    String percent(double v) => '${(v * 100).round()}%';

    Widget slider({
      required String label,
      required String value,
      required double current,
      required double min,
      required double max,
      required int divisions,
      required ValueChanged<double> onChanged,
      String? hint,
      Key? sliderKey,

      /// Set for a share between 0 and 1: it can then be typed in as a percent.
      ValueChanged<double>? typed,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: T(label, size: 11.5, color: p.muted)),
              if (typed != null)
                _PercentField(
                  key: ValueKey('$label-field'),
                  value: current,
                  min: min,
                  onChanged: (v) => controller.edit(() => typed(v)),
                )
              else
                MonoText(value, size: 11.5),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              key: sliderKey,
              value: current.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: (v) => controller.edit(() => onChanged(v)),
            ),
          ),
          if (hint != null) T(hint, size: 11, color: p.muted, maxLines: 3),
        ],
      ),
    );

    return PanelSection(
      'DETECTION',
      children: [
        slider(
          sliderKey: const ValueKey('box-confidence'),
          label: 'Confidence threshold',
          value: percent(d.confidence),
          current: d.confidence,
          min: DetectionSettings.floor,
          max: 1,
          divisions: 99,
          onChanged: (v) => d.confidence = v,
          typed: (v) => d.confidence = v,
        ),
        slider(
          sliderKey: const ValueKey('box-overlap'),
          label: 'NMS overlap limit',
          value: percent(d.overlap),
          current: d.overlap,
          min: 0,
          max: 1,
          divisions: 100,
          onChanged: (v) => d.overlap = v,
          typed: (v) => d.overlap = v,
          hint:
              'A box is dropped when a better one overlaps it by more than '
              'this. Lower removes more.',
        ),
        CheckRow(
          label: 'Remove overlaps between different classes',
          value: d.agnostic,
          onChanged: (v) => controller.edit(() => d.agnostic = v),
        ),
        Labeled(
          'Most boxes to show',
          LineField(
            key: const ValueKey('box-max'),
            width: 80,
            value: '${d.maxBoxes}',
            onChanged: (v) {
              final n = int.tryParse(v.trim());
              if (n != null && n >= 1 && n <= 300) {
                controller.edit(() => d.maxBoxes = n);
              }
            },
          ),
        ),
        if (choices.isNotEmpty)
          Labeled(
            'Classes',
            Btn(
              label: d.classes == null
                  ? 'All ${choices.length} classes'
                  : '${d.classes!.length} of ${choices.length} classes',
              icon: Icons.filter_list_rounded,
              height: 28,
              onClick: () async {
                final chosen = await showDialog<Set<int>?>(
                  context: context,
                  builder: (_) =>
                      ClassPickerDialog(choices: choices, selected: d.classes),
                );
                // Null from the dialog means it was dismissed.
                if (chosen != null) {
                  controller.edit(
                    () => d.classes = chosen.length == choices.length
                        ? null
                        : chosen,
                  );
                }
              },
            ),
          ),
        FoldSection(
          'DISPLAY',
          summary: 'names, scores, line width',
          children: [
            CheckRow(
              label: 'Show class names',
              value: d.showLabels,
              onChanged: (v) => controller.edit(() => d.showLabels = v),
            ),
            CheckRow(
              label: 'Show scores',
              value: d.showScores,
              onChanged: (v) => controller.edit(() => d.showScores = v),
            ),
            slider(
              label: 'Line width',
              value: d.lineWidth.toStringAsFixed(1),
              current: d.lineWidth,
              min: 1,
              max: 6,
              divisions: 10,
              onChanged: (v) => d.lineWidth = v,
            ),
          ],
        ),
        if (!d.isDefault)
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              label: 'Reset detection settings',
              outlined: true,
              height: 28,
              onClick: () => controller.edit(d.reset),
            ),
          ),
      ],
    );
  }
}

/// A percentage typed into a box. Keeps what is being typed (`0.` on the way
/// to `0.3`) and only takes the number once it is a valid one.
class _PercentField extends StatefulWidget {
  const _PercentField({
    super.key,
    required this.value,
    required this.min,
    required this.onChanged,
  });

  /// A share from 0 to 1.
  final double value;
  final double min;
  final ValueChanged<double> onChanged;

  @override
  State<_PercentField> createState() => _PercentFieldState();
}

class _PercentFieldState extends State<_PercentField> {
  late final TextEditingController _controller = TextEditingController(
    text: _format(widget.value),
  );

  static String _format(double share) {
    final percent = share * 100;
    return percent == percent.roundToDouble()
        ? percent.round().toString()
        : percent.toStringAsFixed(1);
  }

  double? _parsed() {
    final v = double.tryParse(_controller.text.trim());
    return v == null ? null : v / 100;
  }

  @override
  void didUpdateWidget(_PercentField old) {
    super.didUpdateWidget(old);
    // The slider moved: show it, unless this box already says the same.
    final typed = _parsed();
    if (typed == null || (typed - widget.value).abs() > 0.0005) {
      _controller.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: 74,
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              textAlign: TextAlign.right,
              cursorHeight: 13,
              cursorColor: p.accent,
              style: TextStyle(
                color: p.text,
                fontSize: 12,
                fontFamily: kMonoFontFamily,
              ),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
              ),
              onChanged: (_) {
                final v = _parsed();
                if (v != null) {
                  widget.onChanged(v.clamp(widget.min, 1.0));
                }
              },
              // Leaving the box with something that was out of range or not a
              // number shows what was actually taken.
              onTapOutside: (_) => _controller.text = _format(widget.value),
              onSubmitted: (_) => _controller.text = _format(widget.value),
            ),
          ),
          Text('%', style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

/// A searchable list of classes to tick. Pops the chosen set, or null when
/// dismissed.
class ClassPickerDialog extends StatefulWidget {
  const ClassPickerDialog({
    super.key,
    required this.choices,
    required this.selected,
  });

  final List<(int, String)> choices;

  /// Null means every class.
  final Set<int>? selected;

  @override
  State<ClassPickerDialog> createState() => _ClassPickerDialogState();
}

class _ClassPickerDialogState extends State<ClassPickerDialog> {
  late final Set<int> _chosen =
      widget.selected?.toSet() ?? {for (final (i, _) in widget.choices) i};
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final c in widget.choices)
        if (c.$2.toLowerCase().contains(_filter.toLowerCase())) c,
    ];
    return ModalScaffold(
      title: 'Classes to show',
      width: 460,
      onClose: () => Navigator.pop(context),
      actions: [
        Btn(label: 'Cancel', onClick: () => Navigator.pop(context)),
        Btn(
          label: 'Apply',
          primary: true,
          onClick: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, _chosen),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LineField(
            key: const ValueKey('class-filter'),
            value: _filter,
            hint: 'Filter classes',
            onChanged: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Btn(
                label: 'All',
                height: 26,
                outlined: true,
                onClick: () => setState(
                  () => _chosen.addAll([for (final (i, _) in shown) i]),
                ),
              ),
              const SizedBox(width: 6),
              Btn(
                label: 'None',
                height: 26,
                outlined: true,
                onClick: () => setState(
                  () => _chosen.removeAll([for (final (i, _) in shown) i]),
                ),
              ),
              const Spacer(),
              T('${_chosen.length} selected', size: 11.5),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 320,
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final (index, name) = shown[i];
                return CheckRow(
                  label: '$name  #$index',
                  value: _chosen.contains(index),
                  onChanged: (v) => setState(
                    () => v ? _chosen.add(index) : _chosen.remove(index),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Vision mode: pick a picture and set how it is prepared.
class ImageInputPanel extends StatelessWidget {
  const ImageInputPanel({
    super.key,
    required this.controller,
    required this.pickers,
  });

  final PlaygroundController controller;
  final PlaygroundPickers pickers;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bytes = controller.imageBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          'IMAGE',
          children: [
            Container(
              height: 170,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border, width: 1),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: controller.imageLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.accent,
                      ),
                    )
                  : bytes == null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.image_outlined, size: 30, color: p.muted),
                        const SizedBox(height: 6),
                        T('No image chosen', size: 12, color: p.muted),
                      ],
                    )
                  : Image.memory(
                      bytes,
                      key: const ValueKey('image-preview'),
                      fit: BoxFit.contain,
                      cacheWidth: 640,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => Padding(
                        padding: const EdgeInsets.all(12),
                        child: T(
                          'No preview for this file. The worker may still be '
                          'able to read it.',
                          size: 12,
                          color: p.muted,
                          align: TextAlign.center,
                          maxLines: 3,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            if (bytes != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: MonoText(
                        '${controller.imageName}  ·  ${formatBytes(bytes.length)}',
                        size: 11.5,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Btn(
                  label: bytes == null ? 'Choose image…' : 'Replace…',
                  icon: Icons.folder_open_outlined,
                  height: 28,
                  onClick: () async {
                    final path = await pickers.pickImage();
                    if (path != null) await controller.loadImage(path);
                  },
                ),
                if (bytes != null) ...[
                  const SizedBox(width: 6),
                  Btn(
                    label: 'Remove',
                    height: 28,
                    outlined: true,
                    onClick: controller.clearImage,
                  ),
                ],
              ],
            ),
            if (controller.imageProblem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: T(problem, size: 12, color: p.err, maxLines: 3),
              ),
            const SizedBox(height: 4),
            T(
              'Up to 25 MiB. The picture is sent to the local worker only.',
              size: 11,
              color: p.muted,
              maxLines: 2,
            ),
          ],
        ),
        OutputSection(controller: controller),
        DetectionSection(controller: controller),
        PreprocessingSection(controller: controller),
        _LabelsSection(
          controller: controller,
          pickers: pickers,
          forMode: PlaygroundMode.image,
          fallback: controller.signature!.labels == null
              ? 'No labels file next to the model: classes show as numbers.'
              : 'Using ${controller.signature!.labels!.count} labels from '
                    'the model folder.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TopKField(controller: controller),
        ),
      ],
    );
  }
}

/// Camera mode: choose a camera and preprocessing.
class CameraInputPanel extends StatelessWidget {
  const CameraInputPanel({
    super.key,
    required this.controller,
    required this.pickers,
  });

  final PlaygroundController controller;
  final PlaygroundPickers pickers;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final list = controller.cameras;
    final streaming = controller.cameraStatus == CameraStatus.streaming;
    final usable = list != null && list.cameras.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          'CAMERA',
          children: [
            Row(
              children: [
                Expanded(
                  child: usable
                      ? DropdownField<int>(
                          value: controller.selectedCamera!,
                          items: [
                            for (final c in list.cameras)
                              (c.index, '${c.name} (#${c.index})'),
                          ],
                          onChanged: streaming ? null : controller.selectCamera,
                        )
                      : Container(
                          height: 30,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(
                            color: p.field.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: p.border, width: 1),
                          ),
                          child: T(
                            controller.listingCameras
                                ? 'Looking for cameras…'
                                : 'No camera available',
                            size: 12.5,
                            color: p.muted,
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                IconBtn(
                  tooltip: 'Look for cameras again',
                  icon: Icons.refresh_rounded,
                  size: 30,
                  onClick: streaming || controller.listingCameras
                      ? null
                      : controller.loadCameras,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Labeled(
              'Frames per second (1 to 30)',
              LineField(
                key: const ValueKey('camera-fps'),
                width: 80,
                value: controller.maxFps,
                enabled: !streaming,
                onChanged: (v) => controller.edit(() => controller.maxFps = v),
              ),
            ),
            Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 13, color: p.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: T(
                    'Frames stay on this computer and are not saved.',
                    size: 11.5,
                    color: p.muted,
                    maxLines: 2,
                  ),
                ),
              ],
            ),
          ],
        ),
        OutputSection(controller: controller),
        DetectionSection(controller: controller),
        PreprocessingSection(controller: controller),
        _LabelsSection(
          controller: controller,
          pickers: pickers,
          forMode: PlaygroundMode.image,
          fallback: controller.signature!.labels == null
              ? 'No labels file next to the model: classes show as numbers.'
              : 'Using ${controller.signature!.labels!.count} labels from '
                    'the model folder.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TopKField(controller: controller),
        ),
      ],
    );
  }
}

/// Text mode.
class TextInputPanel extends StatelessWidget {
  const TextInputPanel({
    super.key,
    required this.controller,
    required this.pickers,
  });

  final PlaygroundController controller;
  final PlaygroundPickers pickers;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final spec = controller.signature!.text!;
    final o = controller.textOptions;
    final viaIds = o.tokenIds.trim().isNotEmpty;
    final tokenizer = o.tokenizerPath ?? spec.tokenizerPath;
    final labelsFallback = spec.labels != null
        ? 'Using ${spec.labels!.length} labels from config.json next to the '
              'model.'
        : 'No labels found: classes show as numbers.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          'TEXT',
          children: [
            LineField(
              key: const ValueKey('text-main'),
              value: o.text,
              hint: 'Type or paste text',
              minLines: 5,
              maxLines: 9,
              enabled: !viaIds,
              onChanged: (v) => controller.edit(() => o.text = v),
            ),
            const SizedBox(height: 8),
            Labeled(
              'Second text (optional, for sentence pairs)',
              LineField(
                key: const ValueKey('text-pair'),
                value: o.pair,
                minLines: 2,
                maxLines: 4,
                enabled: !viaIds,
                onChanged: (v) => controller.edit(() => o.pair = v),
              ),
            ),
            if (viaIds)
              T(
                'Token ids are set, so the text is ignored.',
                size: 11.5,
                color: p.muted,
              ),
          ],
        ),
        PanelSection(
          'TOKENIZER',
          children: [
            T(
              o.tokenizerPath != null
                  ? o.tokenizerPath!.split(RegExp(r'[\\/]')).last
                  : tokenizer != null
                  ? 'Automatic: tokenizer.json next to the model'
                  : 'No tokenizer.json was found next to the model.',
              size: 12,
              color: tokenizer == null && !viaIds ? p.warn : p.muted,
              maxLines: 3,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Btn(
                  label: 'Choose tokenizer.json…',
                  height: 28,
                  onClick: () async {
                    final path = await pickers.pickTokenizer();
                    if (path != null) {
                      controller.edit(() => o.tokenizerPath = path);
                    }
                  },
                ),
                if (o.tokenizerPath != null) ...[
                  const SizedBox(width: 6),
                  Btn(
                    label: 'Use automatic',
                    height: 28,
                    outlined: true,
                    onClick: () =>
                        controller.edit(() => o.tokenizerPath = null),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Labeled(
                    'Max length',
                    LineField(
                      key: const ValueKey('text-max-length'),
                      value: o.maxLength,
                      onChanged: (v) => controller.edit(() => o.maxLength = v),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Labeled(
                    'Padding',
                    DropdownField<TextPadding>(
                      value: o.padding,
                      items: [for (final m in TextPadding.values) (m, m.label)],
                      onChanged: (v) => controller.edit(() => o.padding = v),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        PanelSection(
          'TOKEN IDS (OPTIONAL)',
          children: [
            LineField(
              key: const ValueKey('text-token-ids'),
              value: o.tokenIds,
              hint: '101, 2023, 3185, 102',
              mono: true,
              minLines: 2,
              maxLines: 4,
              onChanged: (v) => controller.edit(() => o.tokenIds = v),
            ),
            const SizedBox(height: 3),
            T(
              'When set, the tokenizer is bypassed and these ids are used.',
              size: 11,
              color: p.muted,
              maxLines: 2,
            ),
          ],
        ),
        _LabelsSection(
          controller: controller,
          pickers: pickers,
          forMode: PlaygroundMode.text,
          fallback: labelsFallback,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TopKField(controller: controller),
        ),
        if (controller.signature!.inputs.any(
          (i) =>
              i.name != spec.inputIds &&
              i.name != spec.attentionMask &&
              i.name != spec.tokenTypeIds,
        ))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            child: T(
              'Inputs the text does not feed are filled with zeros.',
              size: 11.5,
              color: p.muted,
              maxLines: 2,
            ),
          ),
      ],
    );
  }
}

/// Tensors mode: one editor card per model input.
class TensorsInputPanel extends StatelessWidget {
  const TensorsInputPanel({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final options = controller.tensorOptions!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          'INPUTS',
          children: [
            if (options.inputs.isEmpty)
              const NoteBox('This model has no inputs to feed.'),
            for (final input in options.inputs)
              _TensorCard(controller: controller, input: input),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: TopKField(controller: controller),
        ),
      ],
    );
  }
}

class _TensorCard extends StatelessWidget {
  const _TensorCard({required this.controller, required this.input});

  final PlaygroundController controller;
  final TensorInputState input;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final spec = input.spec;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: MonoText(spec.name, size: 12.5, weight: FontWeight.w600),
              ),
              StatusPill(label: spec.dtype, color: p.accent),
            ],
          ),
          const SizedBox(height: 3),
          MonoText(fmtShape(spec.shape), size: 11.5, color: p.muted),
          const SizedBox(height: 10),
          Labeled(
            'Fill',
            DropdownField<FillKind>(
              key: ValueKey('fill-${spec.name}'),
              value: input.fill,
              items: [for (final f in FillKind.values) (f, f.label)],
              onChanged: (v) => controller.edit(() => input.fill = v),
            ),
          ),
          if (input.fill == FillKind.constant)
            Labeled(
              'Value',
              LineField(
                key: ValueKey('constant-${spec.name}'),
                value: input.constant,
                mono: true,
                onChanged: (v) => controller.edit(() => input.constant = v),
              ),
            ),
          if (input.fill == FillKind.inline)
            Labeled(
              'Values as nested JSON lists',
              LineField(
                key: ValueKey('values-${spec.name}'),
                value: input.valuesJson,
                hint: '[[1, 2, 3]]',
                mono: true,
                minLines: 3,
                maxLines: 8,
                onChanged: (v) => controller.edit(() => input.valuesJson = v),
              ),
              hint: 'The list gives the shape. At most 1,000,000 values.',
            ),
          if (input.fill.isRandom)
            Labeled(
              'Seed',
              LineField(
                key: ValueKey('seed-${spec.name}'),
                width: 100,
                value: input.seed,
                mono: true,
                onChanged: (v) => controller.edit(() => input.seed = v),
              ),
            ),
          if (input.fill != FillKind.inline && input.needsShape)
            Labeled(
              'Shape (fill in the named dimensions)',
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < spec.shape.length; i++)
                    SizedBox(
                      width: 78,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          T(
                            spec.shape[i] is String
                                ? spec.shape[i]! as String
                                : spec.shape[i] == null
                                ? 'unknown'
                                : 'fixed',
                            size: 10.5,
                            color: p.muted,
                            maxLines: 1,
                          ),
                          const SizedBox(height: 2),
                          LineField(
                            key: ValueKey('dim-${spec.name}-$i'),
                            value: input.dims[i],
                            mono: true,
                            enabled: input.isEditable(i),
                            onChanged: (v) =>
                                controller.edit(() => input.dims[i] = v),
                          ),
                        ],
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
