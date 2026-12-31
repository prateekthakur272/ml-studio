import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

ModelSignature _model(Map<String, Object?> says) =>
    ModelSignature.fromJson({'model': <String, Object?>{}, ...says});

void main() {
  test('the form starts where the model will be run', () {
    final options = ImageOptions()..startFrom(_model({'normalises': true}));
    expect(options.norm, NormPreset.unit);
    expect(options.resize, ResizeMode.stretch);

    options.startFrom(_model({'fixed_input': true}));
    expect(options.norm, NormPreset.unit);
    expect(options.resize, ResizeMode.letterbox);

    options.startFrom(_model({}));
    expect(options.norm, NormPreset.imagenet);
    expect(options.resize, ResizeMode.stretch);
  });
}
