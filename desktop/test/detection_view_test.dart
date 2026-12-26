import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

void main() {
  test('a detection is read with its boxes and image shape', () {
    final prediction = Prediction.fromJson({
      'output': 'out',
      'kind': 'detection',
      'image_size': [200, 100],
      'boxes': [
        {
          'index': 1,
          'label': 'dog',
          'score': 0.9,
          'box': [0.1, 0.2, 0.3, 0.4],
        },
        {
          'label': 'broken',
          'box': [1],
        },
      ],
    });
    expect(prediction.isDetection, isTrue);
    expect(prediction.aspectRatio, 2);
    expect(prediction.boxes.single.label, 'dog');
    expect(prediction.boxes.single.bottom, 0.4);
  });

  test('output settings are sent only when changed', () {
    const spec = ImageSpec(
      input: 'x',
      layout: 'NCHW',
      channels: 3,
      height: 64,
      width: 64,
      dtype: 'float32',
    );
    final options = ImageOptions();
    final plain = options.toJson(spec, topK: 5);
    expect(plain.keys, isNot(contains('task')));
    expect(plain.keys, isNot(contains('detection')));

    options
      ..output = OutputKind.detection
      ..boxFormat = BoxFormat.yxyx
      ..confidence = '0.5';
    final chosen = options.toJson(spec, topK: 5);
    expect(chosen['task'], 'detection');
    expect(chosen['detection'], {'box_format': 'yxyx', 'confidence': 0.5});
  });
}
