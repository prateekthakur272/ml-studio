import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/settings_store.dart';
import 'package:ml_studio_desktop/features/playground/detection_settings.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

DetectionBox box(int index, double score, List<double> at) => DetectionBox(
  index: index,
  label: 'c$index',
  score: score,
  left: at[0],
  top: at[1],
  right: at[2],
  bottom: at[3],
);

Prediction candidates({bool raw = true}) => Prediction(
  output: 'out',
  kind: 'detection',
  softmaxApplied: false,
  topK: const [],
  raw: raw,
  boxes: [
    box(0, 0.9, [0.1, 0.1, 0.5, 0.5]),
    box(0, 0.8, [0.12, 0.12, 0.52, 0.52]), // the same thing again
    box(1, 0.7, [0.11, 0.11, 0.51, 0.51]), // another class on the same spot
    box(0, 0.6, [0.7, 0.7, 0.9, 0.9]),
    box(2, 0.2, [0.0, 0.7, 0.2, 0.9]),
  ],
);

List<double> scores(List<DetectionBox> boxes) => [
  for (final b in boxes) b.score,
];

void main() {
  test('overlap is intersection over union', () {
    final a = box(0, 1, [0, 0, 1, 1]);
    expect(iou(a, box(0, 1, [0, 0, 1, 1])), 1);
    expect(iou(a, box(0, 1, [2, 2, 3, 3])), 0);
    expect(iou(a, box(0, 1, [0.5, 0, 1.5, 1])), closeTo(1 / 3, 1e-9));
  });

  test('the threshold and the overlap limit choose the boxes', () {
    final s = DetectionSettings();
    // 0.2 is under the threshold; the second 0.8 is on top of the 0.9.
    expect(scores(s.choose(candidates())), [0.9, 0.7, 0.6]);
    s.overlap = 1; // nothing overlaps more than all of it
    expect(scores(s.choose(candidates())), [0.9, 0.8, 0.7, 0.6]);
    s.confidence = 0.65;
    expect(scores(s.choose(candidates())), [0.9, 0.8, 0.7]);
  });

  test('overlaps can count across classes', () {
    final s = DetectionSettings()..agnostic = true;
    expect(scores(s.choose(candidates())), [0.9, 0.6]);
  });

  test('classes and the count can be limited', () {
    final s = DetectionSettings()
      ..confidence = 0
      ..classes = {0, 2};
    expect(scores(s.choose(candidates())), [0.9, 0.6, 0.2]);
    s.maxBoxes = 1;
    expect(scores(s.choose(candidates())), [0.9]);
  });

  test('boxes the worker already thinned are only filtered', () {
    final s = DetectionSettings()..overlap = 0;
    expect(scores(s.choose(candidates(raw: false))), [0.9, 0.8, 0.7, 0.6]);
  });

  test('what the threshold hides is reported', () {
    final s = DetectionSettings();
    expect(s.bestHidden(candidates()), 0.2);
    s.confidence = 0.1;
    expect(s.bestHidden(candidates()), isNull);
    expect(s.shown(candidates()).boxes.length, 4);
  });

  test('settings can be reset', () {
    final s = DetectionSettings()
      ..confidence = 0.5
      ..showLabels = false
      ..classes = {1};
    expect(s.isDefault, isFalse);
    s.reset();
    expect(s.isDefault, isTrue);
  });

  test(
    'settings survive being written and read, and bad values are ignored',
    () {
      final s = DetectionSettings()
        ..confidence = 0.4
        ..overlap = 0.6
        ..agnostic = true
        ..maxBoxes = 20
        ..classes = {3, 5}
        ..showScores = false
        ..lineWidth = 4;
      final back = DetectionSettings()..apply(s.toJson());
      expect(back.toJson(), s.toJson());

      final tampered = DetectionSettings()
        ..apply({
          'confidence': 7,
          'overlap': 'high',
          'max_boxes': 0,
          'line_width': 99,
          'classes': ['a'],
        });
      expect(tampered.isDefault, isTrue);
    },
  );

  test('a store keeps one entry per model and survives a broken file', () {
    final folder = Directory.systemTemp.createTempSync('mls-store');
    addTearDown(() => folder.deleteSync(recursive: true));
    final store = FileSettingsStore('${folder.path}/.mlstudio/playground.json');
    expect(store.load('a'), isNull);
    store.save('a', {'confidence': 0.3});
    store.save('b', {'confidence': 0.6});
    expect(store.load('a'), {'confidence': 0.3});
    expect(store.load('b'), {'confidence': 0.6});
    File('${folder.path}/.mlstudio/playground.json').writeAsStringSync('{nope');
    expect(store.load('a'), isNull);
    store.save('a', {'confidence': 0.1});
    expect(store.load('a'), {'confidence': 0.1});
  });
}
