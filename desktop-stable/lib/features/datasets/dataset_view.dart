import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/charts.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/detection_view.dart';
import '../playground/playground_widgets.dart';
import 'dataset_list.dart';
import 'datasets_controller.dart';

/// The tab of one dataset.
class DatasetView extends StatelessWidget {
  const DatasetView({super.key, required this.controller});

  final DatasetViewController controller;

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
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                T(c.dataset.name, size: 15, weight: FontWeight.w700),
                StatusPill(label: d.format.toUpperCase(), color: p.accent),
                StatusPill(label: taskLabel(d.task), color: p.accent),
                StatusPill(label: '${d.sampleCount} samples', color: p.muted),
                StatusPill(
                  label: '${d.classes.length} classes',
                  color: p.muted,
                ),
                if (d.problemCount > 0)
                  StatusPill(
                    label:
                        '${d.problemCount} problem${d.problemCount == 1 ? '' : 's'}',
                    color: p.warn,
                  ),
                Btn(
                  label: 'Read again',
                  outlined: true,
                  onClick: () => c.load(refresh: true),
                ),
              ],
            ),
            if (c.changed)
              const NoteBox(
                'The annotations have changed since this dataset was added.',
                kind: NoteKind.warning,
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final section in DatasetSection.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Btn(
                      label: section.label,
                      primary: c.section == section,
                      outlined: c.section != section,
                      onClick: () => c.show(section),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: switch (c.section) {
                DatasetSection.samples => _Samples(c, d),
                DatasetSection.statistics => _Statistics(d),
                DatasetSection.problems => _Problems(c, d),
                DatasetSection.split => _Split(c, d),
              },
            ),
          ],
        ),
      );
    },
  );
}

Future<void> _openSample(
  BuildContext context,
  DatasetViewController controller,
  int id,
) => showDialog<void>(
  context: context,
  builder: (context) => ModalScaffold(
    title: 'Sample',
    width: 760,
    onClose: () => Navigator.pop(context),
    actions: [Btn(label: 'Close', onClick: () => Navigator.pop(context))],
    child: FutureBuilder<SampleDetail>(
      future: controller.full(id),
      builder: (context, snapshot) {
        final sample = snapshot.data;
        if (snapshot.hasError) {
          return const T('This sample could not be read.', size: 12.5);
        }
        if (sample == null) return const T('Reading…', size: 12.5);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoText(sample.entry.name, size: 11.5, maxLines: 2),
            const SizedBox(height: 8),
            if (sample.image.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: Center(child: _Picture(sample)),
              ),
            const SizedBox(height: 8),
            if (sample.entry.label case final label?)
              T('Class: $label', size: 12.5),
            if (sample.entry.value case final value?)
              T('Value: $value', size: 12.5),
            if (sample.boxes.isNotEmpty)
              T(
                '${sample.boxes.length} boxes: '
                '${sample.boxes.map((b) => b.label).join(', ')}',
                size: 12,
                maxLines: 6,
              ),
            for (final MapEntry(:key, :value) in sample.row.entries)
              T('$key: $value', size: 12, maxLines: 2),
          ],
        );
      },
    ),
  ),
);

class _Picture extends StatelessWidget {
  const _Picture(this.sample);

  final SampleDetail sample;

  @override
  Widget build(BuildContext context) =>
      sample.boxes.isEmpty || sample.aspectRatio == null
      ? Image.memory(sample.image, fit: BoxFit.contain, gaplessPlayback: true)
      : DetectionView(
          jpeg: sample.image,
          boxes: sample.boxes,
          aspectRatio: sample.aspectRatio,
          showScores: false,
        );
}

class _Samples extends StatelessWidget {
  const _Samples(this.c, this.d);

  final DatasetViewController c;
  final DatasetDescription d;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final page = c.page;
    final size = DatasetViewController.pageSize;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 150,
              child: DropdownField<String>(
                value: c.split,
                items: [
                  ('', 'All splits'),
                  for (final name in d.splits.keys) (name, name),
                ],
                onChanged: (v) => c.filter(split: v),
              ),
            ),
            if (d.classes.isNotEmpty)
              SizedBox(
                width: 220,
                child: DropdownField<int>(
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
            if (page != null) ...[
              T(
                page.total == 0
                    ? 'Nothing matches'
                    : '${c.offset + 1} to ${c.offset + page.samples.length} '
                          'of ${page.total}',
                size: 12,
                color: p.muted,
              ),
              Btn(
                label: 'Previous',
                outlined: true,
                onClick: c.offset == 0
                    ? null
                    : () => c.filter(offset: c.offset - size),
              ),
              Btn(
                label: 'Next',
                outlined: true,
                onClick: c.offset + size >= page.total
                    ? null
                    : () => c.filter(offset: c.offset + size),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: page == null
              ? Center(child: T('Listing…', size: 12, color: p.muted))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    childAspectRatio: 0.95,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: page.samples.length,
                  itemBuilder: (context, i) => _Tile(c, page.samples[i]),
                ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.c, this.entry);

  final DatasetViewController c;
  final SampleEntry entry;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final caption =
        entry.label ??
        (entry.value != null ? '${entry.value}' : '${entry.boxCount} boxes');
    return InkWell(
      key: ValueKey('sample-${entry.id}'),
      onTap: () => _openSample(context, c, entry.id),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: !entry.hasImage
                  ? Center(child: T(entry.name, size: 12, maxLines: 4))
                  : FutureBuilder<SampleDetail>(
                      future: c.thumbnail(entry.id),
                      builder: (context, snapshot) => Center(
                        child: snapshot.hasError
                            ? Icon(Icons.broken_image_outlined, color: p.warn)
                            : snapshot.data == null
                            ? const SizedBox.shrink()
                            : _Picture(snapshot.data!),
                      ),
                    ),
            ),
            const SizedBox(height: 4),
            T(caption, size: 11.5, maxLines: 1),
            T(entry.name, size: 10.5, color: p.muted, maxLines: 1),
          ],
        ),
      ),
    );
  }
}

class _Statistics extends StatelessWidget {
  const _Statistics(this.d);

  final DatasetDescription d;

  Widget _card(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          T(title, size: 12.5, weight: FontWeight.w600),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  Widget _histogram(String title, Histogram h, String unit) => _card(
    title,
    HistogramChart(min: h.min, max: h.max, counts: h.counts, unit: unit),
  );

  @override
  Widget build(BuildContext context) {
    final classes = [...d.classes]..sort((a, b) => b.count.compareTo(a.count));
    final detection = d.task == 'detection';
    String bySplit(DatasetClass c) =>
        c.splits.entries.map((e) => '${e.key} ${e.value}').join(' · ');
    return ListView(
      children: [
        for (final note in d.notes) NoteBox(note),
        _card(
          'Samples per split',
          BarList(
            rows: [for (final e in d.splits.entries) (e.key, e.value, '')],
          ),
        ),
        if (classes.isNotEmpty)
          _card(
            detection ? 'Boxes per class' : 'Samples per class',
            BarList(
              rows: [for (final c in classes) (c.name, c.count, bySplit(c))],
            ),
          ),
        if (detection)
          _card(
            'Totals',
            T(
              '${d.boxCount} boxes · ${d.unlabelledCount} images without boxes',
              size: 12,
            ),
          ),
        if (d.boxesPerImage case final h?)
          _histogram('Boxes per image', h, 'boxes'),
        if (d.boxArea case final h?)
          _histogram('Box size', h, 'fraction of the image area'),
        if (d.imageWidth case final h?) _histogram('Image width', h, 'pixels'),
        if (d.imageHeight case final h?)
          _histogram('Image height', h, 'pixels'),
        if (d.target case final h?) _histogram('Target values', h, 'value'),
      ],
    );
  }
}

class _Problems extends StatelessWidget {
  const _Problems(this.c, this.d);

  final DatasetViewController c;
  final DatasetDescription d;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (d.problems.isEmpty) {
      return Center(
        child: T('No problems were found.', size: 12.5, color: p.muted),
      );
    }
    return ListView.builder(
      itemCount: d.problems.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return T(
            d.problemCount > d.problems.length
                ? 'The first ${d.problems.length} of ${d.problemCount}.'
                : '${d.problemCount} found.',
            size: 12,
            color: p.muted,
          );
        }
        final problem = d.problems[i - 1];
        return InkWell(
          onTap: problem.sample == null
              ? null
              : () => _openSample(context, c, problem.sample!),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 180,
                  child: T(problem.kind, size: 12, color: p.warn),
                ),
                Expanded(child: T(problem.detail, size: 12, maxLines: 2)),
              ],
            ),
          ),
        );
      },
    );
  }
}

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

  void _apply() {
    final shares = [
      for (final s in [_train, _val, _test]) num.tryParse(s.trim()),
    ];
    final seed = int.tryParse(_seed.trim());
    if (shares.any((s) => s == null || s < 0) ||
        seed == null ||
        (shares.fold<num>(0, (a, s) => a + s!) - 100).abs() > 0.001) {
      setState(
        () => _problem =
            'The three percentages must add up to 100, and the '
            'seed must be a whole number.',
      );
      return;
    }
    widget.c.setSplit({
      'train': shares[0]! / 100,
      'val': shares[1]! / 100,
      'test': shares[2]! / 100,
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
            onChanged: set,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final own = widget.c.dataset.splitJson == null;
    return ListView(
      children: [
        T(
          own
              ? "Using the dataset's own splits."
              : "Using this project's split.",
          size: 12.5,
        ),
        const SizedBox(height: 4),
        T(
          [for (final e in widget.d.splits.entries) '${e.key}: ${e.value}']
              .join(' · '),
          size: 12,
          color: p.muted,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            _field('Train %', _train, (v) => _train = v),
            _field('Val %', _val, (v) => _val = v),
            _field('Test %', _test, (v) => _test = v),
            _field('Seed', _seed, (v) => _seed = v),
          ],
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
          'The split is stored in the project. The dataset is not changed.',
          size: 11.5,
          color: p.muted,
        ),
      ],
    );
  }
}
