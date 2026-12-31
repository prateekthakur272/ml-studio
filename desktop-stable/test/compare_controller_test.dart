import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'fake_playground_backend.dart';

Future<PlaygroundController> make(
  FakePlaygroundBackend backend, {
  List<({String name, String path})> siblings = const [],
}) async {
  final c = PlaygroundController(
    backend: backend,
    modelPath: '/models/resnet.onnx',
    modelName: 'resnet.onnx',
    readBytes: (path, max) async => kTinyPng,
    readLabels: (path) async => ['x'],
    siblingModels: () => siblings,
  );
  addTearDown(c.dispose);
  await c.load();
  c.setMode(PlaygroundMode.tensors);
  return c;
}

void main() {
  late FakePlaygroundBackend backend;

  setUp(() {
    backend = FakePlaygroundBackend(signature: sampleSignature());
  });

  test(
    'the same model on the same provider is refused with a reason',
    () async {
      final c = await make(backend);
      expect(c.compare.blocker, contains('same model on the same provider'));
      c.compare.setProviderB('CoreMLExecutionProvider');
      expect(c.compare.blocker, isNull);
    },
  );

  test('the other model gets its own name for the one input', () async {
    final c = await make(backend);
    backend.signaturesByPath['/models/other.onnx'] = sampleSignature(
      inputName: 'images',
    );
    await c.compare.chooseOther('/models/other.onnx');
    await c.compare.start();
    expect((backend.runs[0].options['inputs']! as Map).keys, ['input']);
    expect((backend.runs[1].options['inputs']! as Map).keys, ['images']);
  });

  test('camera input cannot be compared', () async {
    final c = await make(backend);
    c.setMode(PlaygroundMode.camera);
    expect(c.compare.blocker, contains('camera'));
  });

  test('tolerances must be numbers of zero or more', () async {
    final c = await make(backend);
    c.compare.setProviderB('CoreMLExecutionProvider');
    c.compare.edit(() => c.compare.rtol = 'x');
    expect(c.compare.blocker, contains('Tolerance'));
    c.compare.edit(() => c.compare.rtol = '-1');
    expect(c.compare.blocker, contains('Tolerance'));
    c.compare.edit(() => c.compare.rtol = '0');
    expect(c.compare.blocker, isNull);
  });

  test(
    'both runs get the same input, whole outputs, and their own provider',
    () async {
      final c = await make(backend);
      backend.result = resultWithRaw({
        'y': [1, 2, 3],
      });
      c.compare.setProviderB('CoreMLExecutionProvider');
      await c.compare.start();
      expect(backend.runs, hasLength(2));
      expect(backend.runs[0].path, '/models/resnet.onnx');
      expect(backend.runs[0].provider, 'CPUExecutionProvider');
      expect(backend.runs[1].provider, 'CoreMLExecutionProvider');
      expect(backend.runs[0].options['raw_outputs'], isTrue);
      expect(backend.runs[1].options, backend.runs[0].options);
      expect(c.compare.comparison!.matches, isTrue);
      expect(c.compare.running, isFalse);
    },
  );

  test('another model is read first and then run on its own path', () async {
    final c = await make(
      backend,
      siblings: [(name: 'int8.onnx', path: '/models/int8.onnx')],
    );
    backend.resultsByPath['/models/resnet.onnx'] = resultWithRaw({
      'y': [1, 2, 3],
    });
    backend.resultsByPath['/models/int8.onnx'] = resultWithRaw({
      'y': [1, 2.5, 3],
    });
    await c.compare.chooseOther('/models/int8.onnx');
    expect(backend.describedPaths, contains('/models/int8.onnx'));
    expect(c.compare.nameB, 'int8.onnx');
    expect(c.compare.blocker, isNull);
    await c.compare.start();
    expect(backend.runs.map((r) => r.path), [
      '/models/resnet.onnx',
      '/models/int8.onnx',
    ]);
    final found = c.compare.comparison!;
    expect(found.matches, isFalse);
    expect(found.maxAbs, closeTo(0.5, 1e-6));
  });

  test(
    'a model that cannot be read blocks the comparison with its message',
    () async {
      final c = await make(backend);
      backend.describeError = fakeError(
        ErrorCode.invalidRequest,
        'That file is not a model.',
      );
      await c.compare.chooseOther('/models/bad.onnx');
      expect(c.compare.blocker, 'That file is not a model.');
    },
  );

  test('a failure on run A means B is not run', () async {
    final c = await make(backend);
    c.compare.setProviderB('CoreMLExecutionProvider');
    backend.runError = fakeError(ErrorCode.internalError, 'A broke.');
    await c.compare.start();
    expect(c.compare.errorA!.message, 'A broke.');
    expect(backend.runs, hasLength(1));
    expect(c.compare.comparison, isNull);
    expect(c.compare.running, isFalse);
  });

  test("a failure on run B keeps A's result", () async {
    final c = await make(
      backend,
      siblings: [(name: 'int8.onnx', path: '/models/int8.onnx')],
    );
    backend.result = resultWithRaw({
      'y': [1],
    });
    await c.compare.chooseOther('/models/int8.onnx');
    backend.errorsByPath['/models/int8.onnx'] = fakeError(
      ErrorCode.invalidRequest,
      'B has other inputs.',
    );
    await c.compare.start();
    expect(c.compare.errorA, isNull);
    expect(c.compare.resultA, isNotNull);
    expect(c.compare.errorB!.message, 'B has other inputs.');
    expect(c.compare.comparison, isNull);
  });

  test('cancel discards late answers', () async {
    final c = await make(backend);
    c.compare.setProviderB('CoreMLExecutionProvider');
    backend.holdRuns = true;
    final done = c.compare.start();
    await Future<void>.delayed(Duration.zero);
    expect(c.compare.running, isTrue);
    c.compare.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(backend.runs.single.cancelled, isTrue);
    backend.runs.single.completer.complete(sampleResult());
    await done;
    expect(c.compare.running, isFalse);
    expect(c.compare.resultA, isNull);
    expect(backend.runs, hasLength(1), reason: 'B never started');
  });
}
