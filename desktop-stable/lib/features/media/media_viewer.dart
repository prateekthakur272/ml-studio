import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/buttons.dart';
import '../../components/context_menu.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/detection_view.dart';
import '../playground/playground_widgets.dart' show CheckRow;
import 'image_analysis.dart';
import 'media_models.dart';
import 'media_viewer_controller.dart';

/// The viewer of pictures: zoom and pan, the colour under the pointer, one channel at a time, brightness and contrast, a
/// histogram, what is drawn over the picture, and a picture of another open viewer to compare it with. A viewer shows one
/// picture; opening more pictures opens more viewers.
class MediaViewer extends StatelessWidget {
  const MediaViewer({super.key, required this.controller, this.others});

  final MediaViewerController controller;

  /// The pictures of the other open viewers, to compare this one with.
  final List<OpenPicture> Function()? others;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.equal): () =>
            controller.zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.minus): () =>
            controller.zoomBy(0.8),
        const SingleActivator(LogicalKeyboardKey.digit0): controller.fit,
        const SingleActivator(LogicalKeyboardKey.digit1): controller.actualSize,
        const SingleActivator(LogicalKeyboardKey.keyB): controller.toggleBoxes,
        const SingleActivator(LogicalKeyboardKey.keyI): controller.toggleInfo,
        const SingleActivator(LogicalKeyboardKey.keyR): controller.rotate,
        const SingleActivator(LogicalKeyboardKey.keyF): controller.mirror,
        const SingleActivator(LogicalKeyboardKey.keyC): controller.stopCompare,
      },
      child: Focus(
        autofocus: true,
        child: Container(
          color: p.bg,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Toolbar(controller, others),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: _Canvas(controller)),
                      if (controller.showInfo) _Side(controller),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar(this.c, this.others);

  final MediaViewerController c;
  final List<OpenPicture> Function()? others;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget gap([double w = 6]) => SizedBox(width: w);
    Widget divider() => Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: p.border,
    );
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Flexible(
            child: T(
              c.source.title,
              size: 12.5,
              weight: FontWeight.w600,
              maxLines: 1,
            ),
          ),
          const Spacer(),
          IconBtn(
            icon: Icons.remove_rounded,
            tooltip: 'Zoom out  −',
            size: 26,
            iconSize: 15,
            onClick: () => c.zoomBy(0.8),
          ),
          SizedBox(
            width: 52,
            child: Center(
              child: MonoText(
                key: const ValueKey('media-zoom'),
                '${(c.scale * 100).round()}%',
                size: 11.5,
              ),
            ),
          ),
          IconBtn(
            icon: Icons.add_rounded,
            tooltip: 'Zoom in  +',
            size: 26,
            iconSize: 15,
            onClick: () => c.zoomBy(1.25),
          ),
          gap(2),
          IconBtn(
            key: const ValueKey('media-fit'),
            icon: Icons.fit_screen_rounded,
            tooltip: 'Fit to window  0',
            size: 26,
            iconSize: 16,
            onClick: c.fit,
          ),
          IconBtn(
            key: const ValueKey('media-actual'),
            icon: Icons.filter_1_rounded,
            tooltip: 'One pixel to one pixel  1',
            size: 26,
            iconSize: 16,
            onClick: c.actualSize,
          ),
          divider(),
          IconBtn(
            key: const ValueKey('media-rotate'),
            icon: Icons.rotate_90_degrees_cw_rounded,
            tooltip: 'Turn clockwise  R',
            size: 26,
            iconSize: 16,
            onClick: c.rotate,
          ),
          IconBtn(
            key: const ValueKey('media-mirror'),
            icon: Icons.flip_rounded,
            tooltip: 'Mirror  F',
            size: 26,
            iconSize: 16,
            active: c.flip,
            onClick: c.mirror,
          ),
          divider(),
          for (final channel in ViewChannel.values)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: _ChannelButton(c, channel),
            ),
          divider(),
          Tooltip(
            message: c.picture?.media.boxes.isEmpty ?? true
                ? 'This picture has no annotations'
                : 'Draw the annotations on the picture  B',
            child: SizedBox(
              width: 96,
              child: CheckRow(
                key: const ValueKey('media-annotated'),
                label: 'Annotated',
                value: c.showBoxes,
                bottom: 0,
                onChanged: c.picture?.media.boxes.isEmpty ?? true
                    ? null
                    : (_) => c.toggleBoxes(),
              ),
            ),
          ),
          Builder(
            builder: (context) {
              final open = others?.call() ?? const <OpenPicture>[];
              return IconBtn(
                key: const ValueKey('media-compare'),
                icon: Icons.vertical_split_rounded,
                tooltip: c.compare
                    ? 'Stop comparing  C'
                    : open.isEmpty
                    ? 'Open another picture in its own tab to compare with it'
                    : 'Compare with a picture open in another tab',
                size: 26,
                iconSize: 16,
                active: c.compare,
                onClick: c.compare
                    ? c.stopCompare
                    : open.isEmpty
                    ? null
                    : () {
                        final box = context.findRenderObject() as RenderBox;
                        final at = box.localToGlobal(
                          Offset(0, box.size.height),
                        );
                        showContextMenu(context, at, [
                          for (final o in open)
                            MenuAction(
                              o.title,
                              Icons.image_outlined,
                              () => c.compareWith(o.title, o.media),
                            ),
                        ], title: 'Compare with');
                      },
              );
            },
          ),
          IconBtn(
            key: const ValueKey('media-info'),
            icon: Icons.info_outline_rounded,
            tooltip: c.showInfo ? 'Hide the details  I' : 'Show the details  I',
            size: 26,
            iconSize: 16,
            active: c.showInfo,
            onClick: c.toggleInfo,
          ),
        ],
      ),
    );
  }
}

class _ChannelButton extends StatelessWidget {
  const _ChannelButton(this.c, this.channel);

  final MediaViewerController c;
  final ViewChannel channel;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final on = c.channel == channel;
    final color = switch (channel) {
      ViewChannel.red => const Color(0xFFE5534B),
      ViewChannel.green => const Color(0xFF3FB950),
      ViewChannel.blue => const Color(0xFF58A6FF),
      _ => p.text,
    };
    return Tooltip(
      message: channel == ViewChannel.rgb
          ? 'All colours'
          : '${channel.label} channel only, as grey',
      child: GestureDetector(
        key: ValueKey('media-channel-${channel.name}'),
        onTap: () => c.setChannel(channel),
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? p.accent.withValues(alpha: 0.18) : null,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: on ? p.accent : Colors.transparent),
          ),
          child: T(
            channel.label,
            size: 11.5,
            weight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? color : p.muted,
          ),
        ),
      ),
    );
  }
}

// The picture.

class _Canvas extends StatelessWidget {
  const _Canvas(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        if (size != c.viewport) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => c.setViewport(size),
          );
        }
        final picture = c.picture;
        Widget body;
        if (c.problem != null) {
          body = Center(child: T(c.problem!, size: 13, color: p.warn));
        } else if (picture == null) {
          body = Center(
            child: T(
              c.loading ? 'Reading the picture…' : 'Nothing to show.',
              size: 12.5,
              color: p.muted,
            ),
          );
        } else {
          body = ClipRect(
            child: Stack(
              children: [
                InteractiveViewer(
                  transformationController: c.transform,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: MediaViewerController.minScale,
                  maxScale: MediaViewerController.maxScale,
                  child: _Scene(c, picture),
                ),
                if (c.compare) _CompareBar(c),
                if (c.loading)
                  const Positioned(
                    right: 10,
                    top: 10,
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          );
        }
        return Container(
          color: p.dark ? const Color(0xFF16171A) : const Color(0xFFE6E8EC),
          child: body,
        );
      },
    );
  }
}

/// The picture at its own pixel size, so a point of the scene is a pixel of the picture.
class _Scene extends StatelessWidget {
  const _Scene(this.c, this.picture);

  final MediaViewerController c;
  final DecodedPicture picture;

  @override
  Widget build(BuildContext context) {
    final size = c.displaySize;
    final other = c.compare ? c.other : null;
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Layer(c, picture),
          if (other != null)
            ClipRect(
              clipper: _RightOf(c.split),
              child: FittedBox(fit: BoxFit.fill, child: _Layer(c, other)),
            ),
          if (other != null)
            CustomPaint(painter: _SplitLine(c.split, 2 / c.scale)),
        ],
      ),
    );
  }
}

/// A picture, turned and mirrored as asked, with its colours adjusted and its boxes over it.
class _Layer extends StatelessWidget {
  const _Layer(this.c, this.picture);

  final MediaViewerController c;
  final DecodedPicture picture;

  @override
  Widget build(BuildContext context) {
    final scale = c.scale;
    Widget image = RawImage(
      image: picture.image,
      width: picture.width.toDouble(),
      height: picture.height.toDouble(),
      // Crisp pixels once they are big enough to see.
      filterQuality: scale >= 3 ? FilterQuality.none : FilterQuality.medium,
    );
    if (c.adjusted) {
      image = ColorFiltered(
        colorFilter: ColorFilter.matrix(c.matrix),
        child: image,
      );
    }
    final boxes = picture.media.boxes;
    final drawn = SizedBox(
      width: picture.width.toDouble(),
      height: picture.height.toDouble(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          image,
          if (c.showBoxes && boxes.isNotEmpty)
            CustomPaint(
              painter: DetectionBoxPainter(
                boxes,
                true,
                c.showLabels,
                (2 / scale).clamp(0.5, 12),
                (1 / scale).clamp(0.4, 12),
              ),
            ),
        ],
      ),
    );
    return Transform.flip(
      flipX: c.flip,
      child: RotatedBox(quarterTurns: c.quarterTurns, child: drawn),
    );
  }
}

class _RightOf extends CustomClipper<Rect> {
  const _RightOf(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    size.width * fraction,
    0,
    size.width * (1 - fraction),
    size.height,
  );

  @override
  bool shouldReclip(_RightOf old) => old.fraction != fraction;
}

class _SplitLine extends CustomPainter {
  const _SplitLine(this.fraction, this.width);

  final double fraction;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * fraction;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = Colors.white
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_SplitLine old) =>
      old.fraction != fraction || old.width != width;
}

/// The slider that moves the split, and a word on what is shown on each side.
class _CompareBar extends StatelessWidget {
  const _CompareBar(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 8,
      child: Center(
        child: Container(
          width: 420,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: p.panel.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: p.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: T('A  ${c.source.title}', size: 11, maxLines: 1),
                  ),
                  Expanded(
                    child: T(
                      'B  ${c.otherTitle ?? ''}',
                      size: 11,
                      maxLines: 1,
                      align: TextAlign.right,
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                ),
                child: Slider(
                  key: const ValueKey('media-split'),
                  value: c.split,
                  onChanged: c.setSplit,
                ),
              ),
              if (c.otherProblem case final problem?)
                T(problem, size: 11, color: p.warn),
            ],
          ),
        ),
      ),
    );
  }
}

// The side.

class _Side extends StatelessWidget {
  const _Side(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: 270,
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(left: BorderSide(color: p.border)),
      ),
      child: ListView(
        key: const ValueKey('media-side'),
        padding: const EdgeInsets.only(bottom: 14),
        children: [
          _Section('HISTOGRAM', child: _HistogramBox(c)),
          _Section('ADJUST', child: _Adjust(c)),
          _Section('ABOUT', child: _About(c)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          T(
            title,
            size: 10.5,
            weight: FontWeight.w700,
            color: p.muted,
            letterSpacing: 0.6,
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _HistogramBox extends StatelessWidget {
  const _HistogramBox(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = c.analysis;
    if (a == null) {
      return T('Counting the pixels…', size: 11.5, color: p.muted);
    }
    final (low, high) = a.lumaRange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 84,
          decoration: BoxDecoration(
            color: p.field,
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(3),
          ),
          child: CustomPaint(
            key: const ValueKey('media-histogram'),
            painter: _HistogramPainter(a, c.channel, p.muted),
          ),
        ),
        const SizedBox(height: 6),
        T(
          'Mean  R ${a.mean[0].round()}  G ${a.mean[1].round()}  B ${a.mean[2].round()}',
          size: 11,
          color: p.muted,
          maxLines: 1,
        ),
        T(
          'Brightness used: $low to $high of 255'
          '${a.hasAlpha ? ' · has transparency' : ''}',
          size: 11,
          color: p.muted,
          maxLines: 2,
        ),
      ],
    );
  }
}

class _HistogramPainter extends CustomPainter {
  const _HistogramPainter(this.analysis, this.channel, this.axis);

  final ImageAnalysis analysis;
  final ViewChannel channel;
  final Color axis;

  @override
  void paint(Canvas canvas, Size size) {
    final series = switch (channel) {
      ViewChannel.rgb => [
        (analysis.red, const Color(0xFFE5534B)),
        (analysis.green, const Color(0xFF3FB950)),
        (analysis.blue, const Color(0xFF58A6FF)),
      ],
      ViewChannel.red => [(analysis.red, const Color(0xFFE5534B))],
      ViewChannel.green => [(analysis.green, const Color(0xFF3FB950))],
      ViewChannel.blue => [(analysis.blue, const Color(0xFF58A6FF))],
      ViewChannel.luma => [(analysis.luma, const Color(0xFFB0B4BC))],
    };
    var top = 1;
    for (final (bins, _) in series) {
      top = math.max(top, ImageAnalysis.peak(bins));
    }
    // Bars scale by the square root, so a spike at pure black or white does not flatten the rest.
    for (final (bins, color) in series) {
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < 256; i++) {
        final h = math.sqrt(bins[i] / top) * (size.height - 2);
        path.lineTo(size.width * i / 255, size.height - h);
      }
      path.lineTo(size.width, size.height);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: series.length > 1 ? 0.45 : 0.7),
      );
    }
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = axis,
    );
  }

  @override
  bool shouldRepaint(_HistogramPainter old) =>
      old.analysis != analysis || old.channel != channel;
}

class _Adjust extends StatelessWidget {
  const _Adjust(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget slider(
      String label,
      Key key,
      double value,
      double min,
      double max,
      ValueChanged<double> set,
      String shown,
    ) => Column(
      children: [
        Row(
          children: [
            T(label, size: 11.5, color: p.muted),
            const Spacer(),
            MonoText(shown, size: 11),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            key: key,
            value: value,
            min: min,
            max: max,
            onChanged: set,
          ),
        ),
      ],
    );
    return Column(
      children: [
        slider(
          'Brightness',
          const ValueKey('media-brightness'),
          c.brightness,
          -1,
          1,
          c.setBrightness,
          c.brightness.toStringAsFixed(2),
        ),
        slider(
          'Contrast',
          const ValueKey('media-contrast'),
          c.contrast,
          0,
          3,
          c.setContrast,
          '${(c.contrast * 100).round()}%',
        ),
        CheckRow(
          key: const ValueKey('media-invert'),
          label: 'Invert the colours',
          value: c.invert,
          onChanged: c.setInvert,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Btn(
            key: const ValueKey('media-reset'),
            label: 'Reset',
            outlined: true,
            onClick: c.adjusted ? c.resetAdjustments : null,
          ),
        ),
        T(
          'This only changes how the picture is shown here; the file is not touched.',
          size: 10.5,
          color: p.muted,
          maxLines: 3,
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About(this.c);

  final MediaViewerController c;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final picture = c.picture;
    if (picture == null) return const SizedBox.shrink();
    final media = picture.media;
    Widget row(String name, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 78, child: T(name, size: 11.5, color: p.muted)),
          Expanded(child: T(value, size: 11.5, maxLines: 3)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row('Name', c.source.title),
        if (c.source.subtitle case final s?) row('From', s),
        row('Size', '${picture.width} × ${picture.height} px'),
        if (media.label case final label?) row('Label', label),
        for (final MapEntry(:key, :value) in media.info.entries)
          row(key, value),
        if (media.boxes.isNotEmpty) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              T(
                '${media.boxes.length} ${media.boxes.length == 1 ? 'box' : 'boxes'}',
                size: 11.5,
                weight: FontWeight.w600,
              ),
              const Spacer(),
              GestureDetector(
                onTap: c.toggleLabels,
                child: T(
                  c.showLabels ? 'Hide names' : 'Show names',
                  size: 11,
                  color: p.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final box in media.boxes.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: DetectionBoxPainter.colorOf(box.index),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(child: T(box.label, size: 11.5, maxLines: 1)),
                  if (box.score < 1)
                    MonoText(
                      '${(box.score * 100).round()}%',
                      size: 10.5,
                      color: p.muted,
                    ),
                ],
              ),
            ),
          if (media.boxes.length > 12)
            T('and ${media.boxes.length - 12} more', size: 11, color: p.muted),
        ],
      ],
    );
  }
}
