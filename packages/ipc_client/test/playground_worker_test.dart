@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:test/test.dart';

/// The Dart client against the real Python worker, on the fixture models.
/// Camera listing is deliberately not called: it can open a real camera.
void main() {
  final config = WorkerConfig.discover(searchFrom: [Directory.current.path])!;
  final fixtures = File('${config.runtimeDirectory}/../fixtures/playground')
      .absolute
      .path;
  String model(String relative) =>
      File('$fixtures/$relative').resolveSymbolicLinksSync();

  late WorkerManager manager;
  late Uint8List png;

  setUpAll(() async {
    final made = await Process.run(config.pythonExecutable, [
      '-c',
      'import io,sys;from PIL import Image;b=io.BytesIO();'
          'Image.new("RGB",(64,48),(200,30,60)).save(b,"PNG");'
          'sys.stdout.buffer.write(b.getvalue())',
    ], stdoutEncoding: null);
    png = Uint8List.fromList(made.stdout as List<int>);
    manager = WorkerManager(config);
    await manager.start();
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
      manager.client!.describeModel('$fixtures/nope.onnx'),
      throwsA(isA<AppError>()),
    );
    expect(manager.state, WorkerState.ready);
  });
}
