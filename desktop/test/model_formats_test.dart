import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/models/model_formats.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

void main() {
  test('the catalog follows what the runtime described', () {
    expect(
      [for (final f in modelFormats) f.id],
      ['onnx', 'safetensors', 'pytorch', 'tflite', 'gguf', 'numpy'],
    );
    expect(
      [
        for (final f in modelFormats)
          if (f.canRun) f.id,
      ],
      ['onnx', 'tflite'],
    );
    expect(
      [
        for (final f in modelFormats)
          if (f.weightsOnly) f.id,
      ],
      ['safetensors', 'pytorch', 'gguf', 'numpy'],
    );
    expect(formatForPath('/a/B.PTH')!.id, 'pytorch');
    expect(formatForPath('/a/x.npz')!.id, 'numpy');
    expect(formatForPath('/a/x.txt'), isNull);
    expect(formatName('gguf'), 'GGUF');
    expect(formatName('future'), 'future');
    expect(kindLabel('weights_only'), 'weights only');
  });

  test('the picker offers only what the worker reads', () {
    final all = pickerTypeGroups(['onnx', 'gguf', 'mystery']);
    expect(all.first.label, 'All supported models');
    expect(all.first.extensions, ['onnx', 'gguf']);
    expect(all.length, 3);
    final one = pickerTypeGroups(['onnx']);
    expect(one.single.extensions, ['onnx']);
    expect(pickerTypeGroups(const []), isEmpty);
  });

  test('refused kinds are explained by name alone', () {
    for (final name in ['a.pkl', 'a.pickle', 'a.JOBLIB']) {
      final refusal = refusalFor('/x/$name')!;
      expect(refusal.code, ErrorCode.unsafeFormatRequiresConsent);
      expect(refusal.message, contains('never'));
    }
    for (final name in [
      'm.h5',
      'm.keras',
      'm.mlmodel',
      'saved_model.pb',
      'm.engine',
    ]) {
      final refusal = refusalFor('/x/$name')!;
      expect(refusal.code, ErrorCode.unsupportedFormat, reason: name);
      expect(refusal.title, contains('not supported yet'));
    }
    for (final format in modelFormats) {
      for (final extension in format.extensions) {
        expect(refusalFor('/x/m.$extension'), isNull);
      }
    }
  });

  test('running needs a runnable format and inference.run', () {
    expect(playgroundBlockedReason('onnx', ['inference.run']), isNull);
    expect(playgroundBlockedReason('tflite', ['inference.run']), isNull);
    // No worker yet: the playground tab explains that itself.
    expect(playgroundBlockedReason('onnx', null), isNull);
    expect(
      playgroundBlockedReason('onnx', const []),
      contains('cannot run models'),
    );
    expect(
      playgroundBlockedReason('gguf', ['inference.run']),
      'GGUF files cannot be run here yet; open the Tensors view to inspect '
      'the weights',
    );
  });
}
