/// The JSON of `DatasetService` (docs/architecture/datasets.md).
library;

import 'dart:typed_data';

import 'playground_models.dart' show DetectionBox;

Map<String, Object?> _map(Object? v) =>
    v is Map<String, Object?> ? v : const {};
List<Object?> _list(Object? v) => v is List ? v : const [];
int _int(Object? v) => v is num ? v.toInt() : 0;
String _string(Object? v) => v is String ? v : '';
Map<String, int> _counts(Object? v) => {
  for (final e in _map(v).entries) e.key: _int(e.value),
};

/// Equal-width bins between [min] and [max].
class Histogram {
  const Histogram(this.min, this.max, this.counts);

  static Histogram? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    return Histogram(
      (json['min'] as num? ?? 0).toDouble(),
      (json['max'] as num? ?? 0).toDouble(),
      [for (final c in _list(json['counts'])) _int(c)],
    );
  }

  final double min;
  final double max;
  final List<int> counts;
}

class DatasetClass {
  const DatasetClass(this.index, this.name, this.count, this.splits);
  final int index;
  final String name;
  final int count;
  final Map<String, int> splits;
}

class DatasetProblem {
  const DatasetProblem(this.kind, this.sample, this.detail);
  final String kind;
  final int? sample;
  final String detail;
}

class DatasetDescription {
  const DatasetDescription({
    required this.format,
    required this.task,
    required this.fingerprint,
    required this.classes,
    required this.sampleCount,
    required this.boxCount,
    required this.unlabelledCount,
    required this.splits,
    required this.boxesPerImage,
    required this.boxArea,
    required this.imageWidth,
    required this.imageHeight,
    required this.target,
    required this.problems,
    required this.problemCount,
    required this.notes,
  });

  factory DatasetDescription.fromJson(Map<String, Object?> j) =>
      DatasetDescription(
        format: _string(j['format']),
        task: _string(j['task']),
        fingerprint: _string(j['fingerprint']),
        classes: [
          for (final c in _list(j['classes']).map(_map))
            DatasetClass(
              _int(c['index']),
              _string(c['name']),
              _int(c['count']),
              _counts(c['splits']),
            ),
        ],
        sampleCount: _int(j['sample_count']),
        boxCount: _int(j['box_count']),
        unlabelledCount: _int(j['unlabelled_count']),
        splits: _counts(j['splits']),
        boxesPerImage: Histogram.fromJson(j['boxes_per_image']),
        boxArea: Histogram.fromJson(j['box_area']),
        imageWidth: Histogram.fromJson(j['image_width']),
        imageHeight: Histogram.fromJson(j['image_height']),
        target: Histogram.fromJson(j['target']),
        problems: [
          for (final p in _list(j['problems']).map(_map))
            DatasetProblem(
              _string(p['kind']),
              p['sample'] is num ? _int(p['sample']) : null,
              _string(p['detail']),
            ),
        ],
        problemCount: _int(j['problem_count']),
        notes: [for (final n in _list(j['notes'])) _string(n)],
      );

  final String format;
  final String task;
  final String fingerprint;
  final List<DatasetClass> classes;
  final int sampleCount;
  final int boxCount;
  final int unlabelledCount;
  final Map<String, int> splits;
  final Histogram? boxesPerImage;
  final Histogram? boxArea;
  final Histogram? imageWidth;
  final Histogram? imageHeight;

  /// The values of a regression target.
  final Histogram? target;
  final List<DatasetProblem> problems;

  /// All of them; [problems] holds only the first few hundred.
  final int problemCount;
  final List<String> notes;
}

class SampleEntry {
  const SampleEntry({
    required this.id,
    required this.name,
    required this.split,
    required this.hasImage,
    required this.boxCount,
    this.label,
    this.value,
  });

  factory SampleEntry.fromJson(Object? json) {
    final m = _map(json);
    return SampleEntry(
      id: _int(m['id']),
      name: _string(m['name']),
      split: _string(m['split']),
      hasImage: m['has_image'] == true,
      boxCount: _int(m['box_count']),
      label: m['label'] as String?,
      value: (m['value'] as num?)?.toDouble(),
    );
  }

  final int id;
  final String name;
  final String split;
  final bool hasImage;
  final int boxCount;
  final String? label;
  final double? value;
}

class SamplePage {
  const SamplePage(this.total, this.samples);

  factory SamplePage.fromJson(Map<String, Object?> j) => SamplePage(
    _int(j['total']),
    [for (final s in _list(j['samples'])) SampleEntry.fromJson(s)],
  );

  final int total;
  final List<SampleEntry> samples;
}

class SampleDetail {
  const SampleDetail({
    required this.entry,
    required this.image,
    required this.boxes,
    required this.aspectRatio,
    required this.row,
  });

  factory SampleDetail.fromJson(Map<String, Object?> j, Uint8List image) =>
      SampleDetail(
        entry: SampleEntry.fromJson(j),
        image: image,
        boxes: [for (final b in _list(j['boxes'])) ?DetectionBox.fromJson(b)],
        aspectRatio: switch (_list(j['image_size'])) {
          [final num width, final num height] when width > 0 && height > 0 =>
            width / height,
          _ => null,
        },
        row: {
          for (final e in _map(j['row']).entries) e.key: '${e.value ?? ''}',
        },
      );

  final SampleEntry entry;

  /// Empty for a row without a picture.
  final Uint8List image;
  final List<DetectionBox> boxes;
  final double? aspectRatio;
  final Map<String, String> row;
}
