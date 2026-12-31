import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../app/app_services.dart';
import '../../components/chips.dart';
import '../../components/buttons.dart';
import '../../components/card.dart';
import '../../components/charts.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../media/media_models.dart';
import '../playground/detection_view.dart';
import '../playground/playground_widgets.dart';
import 'dataset_list.dart';
import 'datasets_controller.dart';

/// Every tile at the top of a dataset is this tall, so the row is even.
const _tileHeight = 88.0;

/// Colours of the splits, the same in the bar and its legend.
Color splitColor(Pal p, String name) => switch (name) {
  'train' => p.accent,
  'val' || 'valid' || 'validation' => p.warn,
  'test' => p.ok,
  _ => p.muted,
};

/// 1234567 as `1,234,567`.
String grouped(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

/// The middle value of a histogram, taken as the centre of the bin that holds the middle sample.
double? histogramMedian(Histogram h) {
  final total = h.counts.fold<int>(0, (a, b) => a + b);
  if (total == 0 || h.counts.isEmpty) return null;
  final width = (h.max - h.min) / h.counts.length;
  var seen = 0;
  for (var i = 0; i < h.counts.length; i++) {
    seen += h.counts[i];
    if (seen * 2 >= total) return h.min + width * (i + 0.5);
  }
  return h.max;
}

/// The tab of one dataset: what it is at a glance, its samples as pictures that open in the viewer, its statistics, its
/// problems, and how it is split.
class DatasetView extends StatelessWidget {
  const DatasetView({super.key, required this.controller, this.onOpenMedia});

  final DatasetViewController controller;

  /// Opens a set of pictures in the viewer; without it, a picture does nothing when clicked.
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final p = context.pal;
      final c = controller;
      final d = c.description;
      if (c.error case final error?) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              T(error.message, size: 13, maxLines: 6),
              const SizedBox(height: 10),
              Btn(label: 'Retry', onClick: () => c.load(refresh: true)),
            ],
          ),
        );
      }
      if (d == null) {
        return Center(
          child: T('Reading the dataset…', size: 12.5, color: p.muted),
        );
      }
      return Container(
        color: p.bg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(c, d),
            _Tabs(c, d),
            Expanded(
              child: c.section == DatasetSection.samples
                  // Its bar runs edge to edge; it pads its own pictures.
                  ? _Samples(c, d, onOpenMedia)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: switch (c.section) {
                        DatasetSection.statistics => _Statistics(d),
                        DatasetSection.problems => _Problems(c, d, onOpenMedia),
                        _ => _Split(c, d),
                      },
                    ),
            ),
          ],
        ),
      );
    },
  );
}

// The top.

class _Header extends StatelessWidget {
  const _Header(this.c, this.d);

  final DatasetViewController c;
  final DatasetDescription d;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    final width = histogramMedian(d.imageWidth ?? const Histogram(0, 0, []));
    final height = histogramMedian(d.imageHeight ?? const Histogram(0, 0, []));
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      color: p.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: T(
                        c.dataset.name,
                        size: 18,
                        weight: FontWeight.w700,
                        maxLines: 1,
                      ),
                    ),
                    StatusPill(label: d.format.toUpperCase(), color: p.accent),
                    StatusPill(label: taskLabel(d.task), color: p.accent),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Btn(
                label: 'Read again',
                icon: Icons.refresh_rounded,
                outlined: true,
                onClick: () => c.load(refresh: true),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Flexible(
                child: Tooltip(
                  message:
                      'Where the data is. It is never copied into the project.',
                  child: MonoText(c.dataset.path, size: 11.5, color: p.muted),
                ),
              ),
              const SizedBox(width: 4),
              IconBtn(
                key: const ValueKey('dataset-copy-path'),
                icon: Icons.copy_rounded,
                tooltip: 'Copy the path',
                size: 22,
                iconSize: 13,
                onClick: () => services.copyText(c.dataset.path),
              ),
              IconBtn(
                key: const ValueKey('dataset-reveal'),
                icon: Icons.folder_open_rounded,
                tooltip: 'Show in the file manager',
                size: 22,
                iconSize: 14,
                onClick: () => services.reveal(c.dataset.path),
              ),
            ],
          ),
          if (c.changed) ...[
            const SizedBox(height: 8),
            const NoteBox(
              'The annotations have changed since this dataset was added.',
              kind: NoteKind.warning,
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Tile(
                key: const ValueKey('tile-samples'),
                label: 'Samples',
                value: grouped(d.sampleCount),
                note: d.task == 'detection'
                    ? '${grouped(d.boxCount)} boxes'
                    : null,
              ),
              if (d.classes.isNotEmpty)
                _Tile(
                  key: const ValueKey('tile-classes'),
                  label: 'Classes',
                  value: grouped(d.classes.length),
                ),
              if (width != null && height != null)
                _Tile(
                  key: const ValueKey('tile-size'),
                  label: 'Typical size',
                  value: '${width.round()} × ${height.round()}',
                  note: 'pixels, the middle of the dataset',
                ),
              _Tile(
                key: const ValueKey('tile-problems'),
                label: 'Problems',
                value: grouped(d.problemCount),
                color: d.problemCount > 0 ? p.warn : p.ok,
                note: d.problemCount == 0 ? 'none found' : 'see Problems',
                onTap: d.problemCount > 0
                    ? () => c.show(DatasetSection.problems)
                    : null,
              ),
              if (d.splits.isNotEmpty) _SplitTile(d.splits),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final String? note;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Container(
        constraints: const BoxConstraints(minWidth: 130),
        height: _tileHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: p.field,
          borderRadius: BorderRadius.circular(kRadiusSurface),
          border: Border.all(
            color: hovered && onTap != null ? p.accent : p.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            T(label, size: 11, color: p.muted),
            const SizedBox(height: 2),
            T(
              value,
              size: 19,
              weight: FontWeight.w700,
              color: color ?? p.text,
              maxLines: 1,
            ),
            if (note != null) T(note!, size: 10.5, color: p.muted, maxLines: 1),
          ],
        ),
      ),
    );
  }
}

/// How the samples are divided between splits: a bar, and each split's share beneath it.
class _SplitTile extends StatelessWidget {
  const _SplitTile(this.splits);

  final Map<String, int> splits;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final total = splits.values.fold<int>(0, (a, b) => a + b);
    return Container(
      key: const ValueKey('tile-splits'),
      width: 340,
      height: _tileHeight,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(kRadiusSurface),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          T('Splits', size: 11, color: p.muted),
          const SizedBox(height: 8),
          SplitBar(splits: splits),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 2,
            children: [
              for (final e in splits.entries)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: splitColor(p, e.key),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    T(
                      '${e.key} ${grouped(e.value)}'
                      '${total == 0 ? '' : ' · ${(e.value * 100 / total).round()}%'}',
                      size: 11,
                      color: p.muted,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A single bar divided in the proportions of [splits].
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.splits, this.height = 8});

  final Map<String, int> splits;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shown = [
      for (final e in splits.entries)
        if (e.value > 0) e,
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: shown.isEmpty
            ? ColoredBox(color: p.border)
            : Row(
                // Stretched: a box with no child would otherwise shrink to nothing.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in shown)
                    Expanded(
                      flex: e.value,
                      child: ColoredBox(color: splitColor(p, e.key)),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs(this.c, this.d);

  final DatasetViewController c;
  final DatasetDescription d;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    IconData iconOf(DatasetSection s) => switch (s) {
      DatasetSection.samples => Icons.grid_view_rounded,
      DatasetSection.statistics => Icons.bar_chart_rounded,
      DatasetSection.problems => Icons.warning_amber_rounded,
      DatasetSection.split => Icons.call_split_rounded,
    };
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: Alignment.centerLeft,
      color: p.panel,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _Segments(
          segments: [
            for (final section in DatasetSection.values)
              _Segment(
                key: ValueKey('dataset-tab-${section.name}'),
                label: section.label,
                icon: iconOf(section),
                count: switch (section) {
                  DatasetSection.samples => d.sampleCount,
                  DatasetSection.problems => d.problemCount,
                  _ => null,
                },
                alert: section == DatasetSection.problems && d.problemCount > 0,
                selected: c.section == section,
                onTap: () => c.show(section),
              ),
          ],
          wide: true,
        ),
      ),
    );
  }
}

// Samples.

enum _ThumbSize {
  small('S', 130, 'Small pictures'),
  medium('M', 190, 'Medium pictures'),
  large('L', 280, 'Large pictures');

  const _ThumbSize(this.label, this.extent, this.tip);
  final String label;
  final double extent;
  final String tip;
}

class _Samples extends StatefulWidget {
  const _Samples(this.c, this.d, this.onOpenMedia);

  final DatasetViewController c;
  final DatasetDescription d;
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  State<_Samples> createState() => _SamplesState();
}

class _SamplesState extends State<_Samples> {
  _ThumbSize get _size => _ThumbSize.values.firstWhere(
    (s) => s.name == widget.c.thumb,
    orElse: () => _ThumbSize.medium,
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = widget.c, d = widget.d;
    final page = c.page;
    final size = DatasetViewController.pageSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: p.panel,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: MinWidthScroll(
            minWidth: 520,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _Segments(
                          segments: [
                            _Segment(
                              key: const ValueKey('split-all'),
                              label: 'All',
                              count: d.sampleCount,
                              selected: c.split.isEmpty,
                              onTap: () => c.filter(split: ''),
                            ),
                            for (final e in d.splits.entries)
                              _Segment(
                                key: ValueKey('split-${e.key}'),
                                label: e.key,
                                count: e.value,
                                dot: splitColor(p, e.key),
                                selected: c.split == e.key,
                                onTap: () => c.filter(split: e.key),
                              ),
                          ],
                        ),
                        if (d.classes.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 190,
                            child: DropdownField<int>(
                              key: const ValueKey('class-filter'),
                              value: c.classIndex ?? -1,
                              items: [
                                (-1, 'All classes'),
                                for (final k in d.classes) (k.index, k.name),
                              ],
                              onChanged: (v) => c.filter(
                                classIndex: v == -1 ? null : v,
                                allClasses: v == -1,
                              ),
                            ),
                          ),
                        ],
                        if (d.problemCount > 0) ...[
                          const SizedBox(width: 10),
                          AppChip(
                            key: const ValueKey('problems-only'),
                            label: 'Problems only',
                            dot: p.warn,
                            height: 32,
                            selected: c.problemsOnly,
                            onTap: () =>
                                c.filter(problemsOnly: !c.problemsOnly),
                          ),
                        ],
                        if (d.boxCount > 0 || d.task == 'detection') ...[
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 150,
                            child: CheckRow(
                              key: const ValueKey('annotated'),
                              label: 'Annotated',
                              value: c.annotated,
                              bottom: 0,
                              onChanged: c.setAnnotated,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _Segments(
                  segments: [
                    for (final s in _ThumbSize.values)
                      _Segment(
                        key: ValueKey('thumb-${s.name}'),
                        label: s.label,
                        tip: s.tip,
                        selected: _size == s,
                        onTap: () => c.setThumb(s.name),
                      ),
                  ],
                ),
                if (page != null) ...[
                  Container(
                    width: 1,
                    height: 20,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: p.border,
                  ),
                  T(
                    page.total == 0
                        ? 'Nothing matches'
                        : '${grouped(c.offset + 1)}–'
                              '${grouped(c.offset + page.samples.length)} of '
                              '${grouped(page.total)}',
                    key: const ValueKey('page-range'),
                    size: 12,
                    color: p.muted,
                  ),
                  const SizedBox(width: 4),
                  IconBtn(
                    key: const ValueKey('page-previous'),
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Previous page',
                    size: 30,
                    iconSize: 18,
                    onClick: c.offset == 0
                        ? null
                        : () => c.filter(offset: c.offset - size),
                  ),
                  IconBtn(
                    key: const ValueKey('page-next'),
                    icon: Icons.chevron_right_rounded,
                    tooltip: 'Next page',
                    size: 30,
                    iconSize: 18,
                    onClick: c.offset + size >= page.total
                        ? null
                        : () => c.filter(offset: c.offset + size),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: page == null
              ? Center(child: T('Listing…', size: 12, color: p.muted))
              : page.samples.isEmpty
              ? Center(
                  child: T(
                    'No sample matches these filters.',
                    size: 12.5,
                    color: p.muted,
                  ),
                )
              : GridView.builder(
                  key: ValueKey('grid-${_size.name}'),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: _size.extent,
                    childAspectRatio: 1,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemCount: page.samples.length,
                  itemBuilder: (context, i) =>
                      _SampleTile(c, d, page.samples[i], widget.onOpenMedia),
                ),
        ),
      ],
    );
  }
}

/// One choice of a [_Segments] group.
class _Segment {
  const _Segment({
    required this.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.dot,
    this.tip,
    this.icon,
    this.alert = false,
  });

  final Key key;
  final IconData? icon;

  /// The count is a warning.
  final bool alert;
  final String label;
  final int? count;
  final Color? dot;
  final String? tip;
  final bool selected;
  final VoidCallback onTap;
}

/// Choices side by side in one tray, one of them raised (or, for the views of a page, filled with the accent's tone).
class _Segments extends StatelessWidget {
  const _Segments({required this.segments, this.wide = false});

  final List<_Segment> segments;

  /// The views of a page: roomier, and the chosen one filled with the accent's container tone.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            _SegmentButton(segments[i], wide: wide),
          ],
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton(this.s, {this.wide = false});

  final _Segment s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget body = HoverBuilder(
      key: s.key,
      cursor: SystemMouseCursors.click,
      onTap: s.onTap,
      builder: (context, hovered) {
        final fg = s.selected
            ? (wide ? p.selectedText : p.text)
            : (hovered ? p.text : (s.alert ? p.warn : p.muted));
        return Container(
          height: 28,
          padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: s.selected
                ? (wide ? p.selected : p.bg)
                : hovered
                ? p.hover
                : null,
            borderRadius: BorderRadius.circular(8),
            boxShadow: s.selected && !wide
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: p.dark ? 0.5 : 0.12,
                      ),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (s.icon != null) ...[
                Icon(
                  s.icon,
                  size: 15,
                  color: s.selected && wide ? p.accent : fg,
                ),
                const SizedBox(width: 7),
              ],
              if (s.dot != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: s.dot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              T(
                s.label,
                size: 12.5,
                // One weight, so choosing never changes the width.
                weight: FontWeight.w500,
                color: fg,
                maxLines: 1,
              ),
              if (s.count != null) ...[
                const SizedBox(width: 6),
                if (s.alert)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: p.err,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: T(
                      grouped(s.count!),
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: p.bg,
                    ),
                  )
                else
                  T(grouped(s.count!), size: 11, color: p.muted),
              ],
            ],
          ),
        );
      },
    );
    if (s.tip != null) body = Tooltip(message: s.tip!, child: body);
    return body;
  }
}

class _SampleTile extends StatelessWidget {
  const _SampleTile(this.c, this.d, this.entry, this.onOpenMedia);

  final DatasetViewController c;
  final DatasetDescription d;
  final SampleEntry entry;
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final caption =
        entry.label ??
        (entry.value != null
            ? '${entry.value}'
            : entry.boxCount > 0
            ? '${entry.boxCount} ${entry.boxCount == 1 ? 'box' : 'boxes'}'
            : null);
    final classIndex = entry.label == null
        ? null
        : d.classes.where((k) => k.name == entry.label).firstOrNull?.index;
    final tint = classIndex == null
        ? p.accent
        : DetectionBoxPainter.colorOf(classIndex);
    return HoverBuilder(
      key: ValueKey('sample-${entry.id}'),
      cursor: entry.hasImage
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onTap: entry.hasImage && onOpenMedia != null
          ? () => onOpenMedia!(c.mediaPicture(entry.id))
          : null,
      builder: (context, hovered) => Container(
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(kRadiusSurface),
          // The same width either way: only the colour changes, so nothing moves.
          border: Border.all(color: hovered ? p.accent : p.border),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(kRadiusSurface - 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The picture, cropped to fill, with a grey behind it while it is read.
              Expanded(
                child: ColoredBox(
                  color: p.field,
                  child: !entry.hasImage
                      ? Center(
                          child: Icon(
                            Icons.description_outlined,
                            color: p.muted,
                          ),
                        )
                      : FutureBuilder<SampleDetail>(
                          future: c.thumbnail(entry.id),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: p.warn,
                                ),
                              );
                            }
                            final sample = snapshot.data;
                            if (sample == null) return const SizedBox.shrink();
                            return _Picture(sample, annotated: c.annotated);
                          },
                        ),
                ),
              ),
              // What it is, under the picture and not on it.
              Container(
                height: 52,
                padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: p.border)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: T(
                            entry.name,
                            size: 12,
                            weight: FontWeight.w500,
                            maxLines: 1,
                          ),
                        ),
                        if (entry.split.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: entry.split,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: splitColor(p, entry.split),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (caption != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: tint,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: T(
                              caption,
                              size: 11,
                              color: p.muted,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sample's picture, filling its tile; with its boxes over it when it has some.
class _Picture extends StatelessWidget {
  const _Picture(this.sample, {required this.annotated});

  final SampleDetail sample;

  /// Draw the boxes the sample has on it.
  final bool annotated;

  @override
  Widget build(BuildContext context) {
    if (!annotated || sample.boxes.isEmpty || sample.aspectRatio == null) {
      return Image.memory(
        sample.image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, _, _) => Center(
          child: Icon(Icons.broken_image_outlined, color: context.pal.warn),
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: sample.aspectRatio! * 200,
        height: 200,
        child: DetectionView(
          jpeg: sample.image,
          boxes: sample.boxes,
          aspectRatio: sample.aspectRatio,
          showScores: false,
          showLabels: false,
          lineWidth: 2,
        ),
      ),
    );
  }
}

// Statistics.

class _Statistics extends StatelessWidget {
  const _Statistics(this.d);

  final DatasetDescription d;

  /// A card and a fair guess of how tall it comes out, which is what the grid places it by.
  (double, Widget) _card(
    BuildContext context,
    String title,
    Widget child, {
    required double height,
    String? note,
  }) {
    final p = context.pal;
    return (
      height + (note == null ? 0 : 16),
      PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            T(title, size: 12.5, weight: FontWeight.w600),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: T(note, size: 11, color: p.muted, maxLines: 2),
              ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }

  (double, Widget) _histogram(
    BuildContext context,
    String title,
    Histogram h,
    String unit,
  ) {
    final middle = histogramMedian(h);
    return _card(
      context,
      title,
      HistogramChart(min: h.min, max: h.max, counts: h.counts, unit: unit),
      height: 200,
      note: middle == null
          ? null
          : 'Middle value ${HistogramChart.number(middle)} $unit',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final classes = [...d.classes]..sort((a, b) => b.count.compareTo(a.count));
    final detection = d.task == 'detection';
    String bySplit(DatasetClass c) =>
        c.splits.entries.map((e) => '${e.key} ${e.value}').join(' · ');
    final counts = [for (final c in classes) c.count].where((n) => n > 0);
    final imbalance = counts.length < 2
        ? null
        : counts.reduce((a, b) => a > b ? a : b) /
              counts.reduce((a, b) => a < b ? a : b);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        for (final note in d.notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: NoteBox(note),
          ),
        _Staggered(
          cards: [
            if (d.splits.isNotEmpty)
              _card(
                context,
                'Samples per split',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SplitBar(splits: d.splits, height: 10),
                    const SizedBox(height: 10),
                    BarList(
                      name: 'Split',
                      count: 'Samples',
                      rows: [
                        for (final e in d.splits.entries) (e.key, e.value, ''),
                      ],
                    ),
                  ],
                ),
                height: 105 + 34.0 * d.splits.length,
              ),
            if (classes.isNotEmpty)
              _card(
                context,
                detection ? 'Boxes per class' : 'Samples per class',
                BarList(
                  name: 'Class',
                  count: detection ? 'Boxes' : 'Samples',
                  rows: [
                    for (final c in classes) (c.name, c.count, bySplit(c)),
                  ],
                ),
                height: 90 + 34.0 * classes.length,
                note: imbalance == null
                    ? null
                    : imbalance >= 5
                    ? 'Unbalanced: the largest class has ${imbalance.toStringAsFixed(1)}× '
                          'as many as the smallest.'
                    : 'Reasonably balanced (largest ${imbalance.toStringAsFixed(1)}× the smallest).',
              ),
            if (detection)
              _card(
                context,
                'Totals',
                T(
                  '${grouped(d.boxCount)} boxes · ${grouped(d.unlabelledCount)} images without boxes',
                  size: 12,
                  color: p.text,
                  maxLines: 3,
                ),
                height: 70,
              ),
            if (d.boxesPerImage case final h?)
              _histogram(context, 'Boxes per image', h, 'boxes'),
            if (d.boxArea case final h?)
              _histogram(context, 'Box size', h, 'of the image area'),
            if (d.imageWidth case final h?)
              _histogram(context, 'Image width', h, 'px'),
            if (d.imageHeight case final h?)
              _histogram(context, 'Image height', h, 'px'),
            if (d.target case final h?)
              _histogram(context, 'Target values', h, ''),
          ],
        ),
      ],
    );
  }
}

/// Cards in as many columns as fit, each placed under the shortest column so the columns end near each other and no
/// room is left empty.
class _Staggered extends StatelessWidget {
  const _Staggered({required this.cards});

  /// A card and a guess of its height.
  final List<(double, Widget)> cards;

  static const _gap = 12.0, _least = 360.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = ((box.maxWidth + _gap) / (_least + _gap)).floor().clamp(
        1,
        4,
      );
      final columns = [for (var i = 0; i < count; i++) <Widget>[]];
      final heights = List<double>.filled(count, 0);
      for (final (height, card) in cards) {
        var at = 0;
        for (var i = 1; i < count; i++) {
          if (heights[i] < heights[at]) at = i;
        }
        if (columns[at].isNotEmpty) {
          columns[at].add(const SizedBox(height: _gap));
        }
        columns[at].add(card);
        heights[at] += height + _gap;
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: _gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: columns[i],
              ),
            ),
          ],
        ],
      );
    },
  );
}

// Problems.

class _Problems extends StatelessWidget {
  const _Problems(this.c, this.d, this.onOpenMedia);

  final DatasetViewController c;
  final DatasetDescription d;
  final void Function(MediaPicture picture)? onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (d.problems.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 30, color: p.ok),
            const SizedBox(height: 8),
            T('No problems were found.', size: 13, color: p.muted),
          ],
        ),
      );
    }
    final kinds = <String, int>{};
    for (final problem in d.problems) {
      kinds[problem.kind] = (kinds[problem.kind] ?? 0) + 1;
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final e in kinds.entries)
              StatusPill(label: '${e.key}  ${e.value}', color: p.warn),
          ],
        ),
        const SizedBox(height: 6),
        T(
          d.problemCount > d.problems.length
              ? 'The first ${grouped(d.problems.length)} of ${grouped(d.problemCount)}.'
              : '${grouped(d.problemCount)} found.',
          size: 12,
          color: p.muted,
        ),
        const SizedBox(height: 8),
        for (final problem in d.problems)
          HoverBuilder(
            cursor: problem.sample == null
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onTap: problem.sample == null || onOpenMedia == null
                ? null
                : () => onOpenMedia!(c.mediaPicture(problem.sample!)),
            builder: (context, hovered) => Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: hovered && problem.sample != null ? p.hover : p.panel,
                borderRadius: BorderRadius.circular(kRadiusControl),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 15, color: p.warn),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 170,
                    child: T(
                      problem.kind,
                      size: 12,
                      color: p.warn,
                      maxLines: 1,
                    ),
                  ),
                  Expanded(child: T(problem.detail, size: 12, maxLines: 2)),
                  if (problem.sample != null)
                    Icon(Icons.open_in_new_rounded, size: 14, color: p.muted),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// Split.

class _Split extends StatefulWidget {
  const _Split(this.c, this.d);

  final DatasetViewController c;
  final DatasetDescription d;

  @override
  State<_Split> createState() => _SplitState();
}

class _SplitState extends State<_Split> {
  String _train = '80', _val = '10', _test = '10', _seed = '1';
  String? _problem;

  /// The three shares as fractions, or null when they are not usable.
  List<num>? _shares() {
    final shares = [
      for (final s in [_train, _val, _test]) num.tryParse(s.trim()),
    ];
    if (shares.any((s) => s == null || s < 0) ||
        (shares.fold<num>(0, (a, s) => a + s!) - 100).abs() > 0.001) {
      return null;
    }
    return [for (final s in shares) s! / 100];
  }

  void _apply() {
    final shares = _shares();
    final seed = int.tryParse(_seed.trim());
    if (shares == null || seed == null) {
      setState(
        () => _problem =
            'The three percentages must add up to 100, and the '
            'seed must be a whole number.',
      );
      return;
    }
    widget.c.setSplit({
      'train': shares[0],
      'val': shares[1],
      'test': shares[2],
      'seed': seed,
    });
  }

  Widget _field(String label, String value, ValueChanged<String> set) =>
      SizedBox(
        width: 90,
        child: Labeled(
          label,
          LineField(
            key: ValueKey('split-$label'),
            value: value,
            onChanged: (v) => setState(() {
              set(v);
              _problem = null;
            }),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final own = widget.c.dataset.splitJson == null;
    final shares = _shares();
    final total = widget.d.sampleCount;
    Widget card(List<Widget> children) => Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: AppCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        card([
          T(
            own
                ? "Using the dataset's own splits."
                : "Using this project's split.",
            size: 13,
            weight: FontWeight.w600,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SplitBar(splits: widget.d.splits, height: 10),
          ),
          const SizedBox(height: 6),
          T(
            [
              for (final e in widget.d.splits.entries)
                '${e.key}: ${grouped(e.value)}',
            ].join(' · '),
            size: 12,
            color: p.muted,
          ),
        ]),
        card([
          T('Split it differently', size: 13, weight: FontWeight.w600),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              _field('Train %', _train, (v) => _train = v),
              _field('Val %', _val, (v) => _val = v),
              _field('Test %', _test, (v) => _test = v),
              _field('Seed', _seed, (v) => _seed = v),
            ],
          ),
          if (shares != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: T(
                'That makes about ${grouped((total * shares[0]).round())} to train, '
                '${grouped((total * shares[1]).round())} to validate and '
                '${grouped((total * shares[2]).round())} to test.',
                key: const ValueKey('split-preview'),
                size: 12,
                color: p.muted,
                maxLines: 2,
              ),
            ),
          if (_problem case final problem?)
            NoteBox(problem, kind: NoteKind.warning),
          const SizedBox(height: 8),
          Row(
            children: [
              Btn(label: 'Apply split', primary: true, onClick: _apply),
              const SizedBox(width: 8),
              if (!own)
                Btn(
                  label: "Use the dataset's own",
                  outlined: true,
                  onClick: () => widget.c.setSplit(null),
                ),
            ],
          ),
          const SizedBox(height: 10),
          T(
            'The split is stored in the app, for this project. The dataset is not changed.',
            size: 11.5,
            color: p.muted,
          ),
        ]),
      ],
    );
  }
}
