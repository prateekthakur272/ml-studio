import 'dart:convert';
import 'dart:typed_data';

import 'dataset_models.dart';

/// The host's dataset answers (camelCase, `studio-host`) read as the models the
/// screens already use, which were made for the dataset service's own JSON
/// (snake_case). Only names change; no value does.

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};
List<Object?> _list(Object? v) => v is List ? v.cast<Object?>() : const [];

DatasetDescription descriptionFromHost(Object? reply) {
  final j = _map(reply);
  return DatasetDescription.fromJson({
    'format': j['format'],
    'task': j['task'],
    'fingerprint': j['fingerprint'],
    'classes': j['classes'],
    'sample_count': j['sampleCount'],
    'box_count': j['boxCount'],
    'unlabelled_count': j['unlabelledCount'],
    'splits': j['splits'],
    'boxes_per_image': j['boxesPerImage'],
    'box_area': j['boxArea'],
    'image_width': j['imageWidth'],
    'image_height': j['imageHeight'],
    'target': j['target'],
    'problems': j['problems'],
    'problem_count': j['problemCount'],
    'notes': j['notes'],
  });
}

Map<String, Object?> _entry(Map<String, Object?> e) => {
  'id': e['id'],
  'name': e['name'],
  'split': e['split'],
  'label': e['label'],
  'has_image': e['hasImage'],
  'box_count': e['boxCount'],
};

SamplePage pageFromHost(Object? reply) {
  final j = _map(reply);
  return SamplePage.fromJson({
    'total': j['total'],
    'samples': [for (final s in _list(j['samples'])) _entry(_map(s))],
  });
}

SampleDetail sampleFromHost(Object? reply) {
  final j = _map(reply);
  final boxes = [
    for (final (i, b) in _list(j['boxes']).indexed)
      {
        'index': i,
        'label': _map(b)['label'],
        'score': _map(b)['score'],
        'box': _map(b)['corners'],
      },
  ];
  final image = j['imageBase64'];
  return SampleDetail.fromJson({
    ..._entry(j),
    'has_image': image is String && image.isNotEmpty,
    'box_count': boxes.length,
    'boxes': boxes,
    'image_size': j['imageSize'],
    'row': j['row'],
  }, image is String ? base64Decode(image) : Uint8List(0));
}
