@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'system.dart';

/// The Dart client against the real Python worker, on the fixture models.
/// Camera listing is deliberately not called: it can open a real camera.
void main() {
  final config = systemRuntime();
  String model(String relative) =>
      File(fixture('playground/$relative')).resolveSymbolicLinksSync();

  late WorkerManager manager;
  late Uint8List png;

  setUpAll(() async {
    png = _solidPng(64, 48, 200, 30, 60);
    manager = WorkerManager(config);
    await manager.start();
    manager.project = await systemProject();
    expect(manager.state, WorkerState.ready, reason: manager.error?.details);
  });
  tearDownAll(() => manager.dispose());

  test('advertises the inference operations', () {
    expect(
      manager.info!.supportedOperations,
      containsAll(['inference.run', 'inference.image', 'inference.text']),
    );
  });

  test('describes and runs an image classifier', () async {
    final path = model('image_nchw/classifier.onnx');
    final signature = await manager.client!.describeModel(path);
    expect(signature.suggestedMode, 'image');
    final result = await manager.client!.runInference(path, 'image', {
      'normalize': {'preset': 'imagenet'},
      'top_k': 3,
    }, image: png);
    final top = result.predictions.single.topK;
    expect(top, hasLength(3));
    expect(top.first.label, isNotNull);
    expect(top.first.score, greaterThanOrEqualTo(top.last.score));
  });

  test('runs a text classifier with its tokenizer and labels', () async {
    final path = model('text_classifier/sentiment.onnx');
    expect((await manager.client!.describeModel(path)).suggestedMode, 'text');
    final result = await manager.client!.runInference(path, 'text', {
      'text': 'this movie was great',
    });
    expect(result.tokens!.ids, isNotEmpty);
    expect(result.predictions.single.topK.map((e) => e.label), contains('POS'));
  });

  test('runs a generic model in tensors mode', () async {
    final path = model('tensors_multi/gather_mul.onnx');
    final result = await manager.client!.runInference(path, 'tensors', {
      'inputs': <String, Object?>{},
    });
    expect(result.outputs, isNotEmpty);
    expect(result.outputs.first.stats, isNotNull);
  });

  test('refuses a model that refers to files outside its folder', () async {
    await expectLater(
      manager.client!.describeModel(model('unsafe_external/escape.onnx')),
      throwsA(
        isA<AppError>()
            .having((e) => e.code, 'code', ErrorCode.artifactCorrupt)
            .having(
              (e) => e.message,
              'message',
              contains('outside its folder'),
            ),
      ),
    );
  });

  test('a missing model is a coded error, not a crash', () async {
    await expectLater(
      manager.client!.describeModel(fixture('playground/nope.onnx')),
      throwsA(isA<AppError>()),
    );
    expect(manager.state, WorkerState.ready);
  });
}

/// A one-colour RGB PNG, so the test needs no image library.
Uint8List _solidPng(int width, int height, int r, int g, int b) {
  int crc(List<int> bytes) {
    var c = 0xFFFFFFFF;
    for (final byte in bytes) {
      c ^= byte;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
    }
    return c ^ 0xFFFFFFFF;
  }

  List<int> word(int v) => [
    v >> 24 & 255,
    v >> 16 & 255,
    v >> 8 & 255,
    v & 255,
  ];
  List<int> chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    return [...word(data.length), ...body, ...word(crc(body))];
  }

  final rows = [
    for (var y = 0; y < height; y++) ...[
      0,
      for (var x = 0; x < width; x++) ...[r, g, b],
    ],
  ];
  return Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ...chunk('IHDR', [...word(width), ...word(height), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', ZLibCodec().encode(rows)),
    ...chunk('IEND', const []),
  ]);
}
