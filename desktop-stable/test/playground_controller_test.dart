import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/workspace_state.dart';

import 'fake_playground_backend.dart';

import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

Future<PlaygroundController> make(
  FakePlaygroundBackend backend, {
  int maxHistory = 20,
  LogStore? log,
  BoundedReaderForTest? reader,
}) async {
  final c = PlaygroundController(
    backend: backend,
    modelPath: '/models/resnet.onnx',
    modelName: 'resnet.onnx',
    maxHistory: maxHistory,
    log: log,
    readBytes: reader ?? (path, max) async => kTinyPng,
    readLabels: (path) async => ['a', 'b', 'c'],
  );
  addTearDown(c.dispose);
  await c.load();
  return c;
}

typedef BoundedReaderForTest = Future<Uint8List> Function(String, int);

ModelSignature tensorsOnly() => ModelSignature.fromJson({
  'model': {'name': 'm'},
  'inputs': [
    {
      'name': 'x',
      'dtype': 'float32',
      'shape': ['batch', 16],
    },
    {
      'name': 'k',
      'dtype': 'int64',
      'shape': [2, 3],
    },
  ],
  'outputs': [
    {
      'name': 'y',
      'dtype': 'float32',
      'shape': ['batch', 4],
    },
  ],
  'providers': ['CPUExecutionProvider'],
  'suggested_mode': 'tensors',
  'capabilities': {'tensors': true},
});

void main() {
  group('mode defaults and availability', () {
    test('uses the suggested mode', () async {
      for (final (suggested, expected) in [
        ('image', PlaygroundMode.image),
        ('text', PlaygroundMode.text),
        ('tensors', PlaygroundMode.tensors),
      ]) {
        final c = await make(
          FakePlaygroundBackend(
            signature: sampleSignature(suggested: suggested),
          ),
        );
        expect(c.mode, expected, reason: suggested);
      }
    });

    test('falls back when the suggested mode is unavailable', () async {
      final c = await make(
        FakePlaygroundBackend(
          signature: sampleSignature(suggested: 'image', image: false),
        ),
      );
      expect(c.mode, PlaygroundMode.tensors);
      expect(c.unavailableReason(PlaygroundMode.image), contains('Pillow'));
    });

    test('a model with only tensors support explains the others', () async {
      final c = await make(FakePlaygroundBackend(signature: tensorsOnly()));
      expect(c.mode, PlaygroundMode.tensors);
      expect(c.unavailableReason(PlaygroundMode.image), isNotNull);
      expect(c.unavailableReason(PlaygroundMode.text), contains('tokenizers'));
      expect(c.unavailableReason(PlaygroundMode.camera), contains('OpenCV'));
      expect(c.unavailableReason(PlaygroundMode.tensors), isNull);
    });

    test('capability true but no matching input is still explained', () async {
      final sig = ModelSignature.fromJson({
        'inputs': <Object>[],
        'capabilities': {'image': true, 'text': true, 'camera': true},
      });
      final c = await make(FakePlaygroundBackend(signature: sig));
      expect(c.unavailableReason(PlaygroundMode.image), contains('no image'));
      expect(c.unavailableReason(PlaygroundMode.text), contains('input_ids'));
      expect(c.unavailableReason(PlaygroundMode.camera), contains('no image'));
    });

    test('the user can always change mode, unless it is unavailable', () async {
      final c = await make(
        FakePlaygroundBackend(signature: sampleSignature(camera: false)),
      );
      c.setMode(PlaygroundMode.text);
      expect(c.mode, PlaygroundMode.text);
      c.setMode(PlaygroundMode.camera);
      expect(c.mode, PlaygroundMode.text);
    });

    test('provider defaults to CPU; max length from the signature', () async {
      final c = await make(FakePlaygroundBackend(signature: sampleSignature()));
      expect(c.provider, 'CPUExecutionProvider');
      expect(c.textOptions.maxLength, '128');
    });

    test(
      'a failing describe is kept as an error with a diagnostic id',
      () async {
        final log = LogStore();
        final backend = FakePlaygroundBackend(signature: sampleSignature())
          ..describeError = fakeError(
            ErrorCode.dependencyMissing,
            'no onnxruntime',
          );
        final c = await make(backend, log: log);
        expect(c.signature, isNull);
        expect(c.loadError!.code, ErrorCode.dependencyMissing);
        expect(c.loadError!.diagnosticId, isNotEmpty);
        expect(log.lines.single, contains(c.loadError!.diagnosticId));
        backend.describeError = null;
        await c.load();
        expect(c.loadError, isNull);
        expect(c.signature, isNotNull);
      },
    );
  });

  group('option building', () {
    test('image mode defaults', () async {
      final c = await make(FakePlaygroundBackend(signature: sampleSignature()));
      final o = c.buildOptions();
      expect(o['input'], 'input');
      expect(o['layout'], 'NCHW');
      expect(o['height'], 224);
      expect(o['width'], 224);
      expect(o['resize'], 'stretch');
      expect(o['channel_order'], 'rgb');
      expect(o['grayscale'], false);
      expect(o['normalize'], {'preset': 'imagenet'});
      expect(o['top_k'], 5);
      expect(o.containsKey('labels'), isFalse);
      expect(o.containsKey('other_inputs'), isFalse);
    });

    test('image options reflect the user choices', () async {
      final c = await make(FakePlaygroundBackend(signature: sampleSignature()));
      c.imageOptions
        ..resize = ResizeMode.letterbox
        ..bgr = true
        ..norm = NormPreset.custom
        ..scale = '0.5'
        ..mean = '1, 2, 3'
        ..std = '4';
      c.setTopK(3);
      await c.loadLabels('/x/labels.txt', PlaygroundMode.image);
      final o = c.buildOptions();
      expect(o['resize'], 'letterbox');
      expect(o['channel_order'], 'bgr');
      expect(o['normalize'], {
        'preset': 'custom',
        'scale': 0.5,
        'mean': [1.0, 2.0, 3.0],
        'std': [4.0],
      });
      expect(o['top_k'], 3);
      expect(o['labels'], ['a', 'b', 'c']);
    });

    test('dynamic sizes are required and bounded', () async {
      final c = await make(
        FakePlaygroundBackend(signature: sampleSignature(dynamicSize: true)),
      );
      await c.loadImage('/p.png');
      expect(c.runBlocker, contains('Height is required'));
      c.imageOptions.height = '0';
      expect(c.runBlocker, contains('between 1'));
      c.imageOptions
        ..height = '320'
        ..width = 'abc';
      expect(c.runBlocker, contains('Width must be a whole number'));
      c.imageOptions.width = '480';
      expect(c.runBlocker, isNull);
      expect(c.buildOptions()['height'], 320);
      expect(c.buildOptions()['width'], 480);
    });

    test('custom normalisation is validated', () async {
      final c = await make(FakePlaygroundBackend(signature: sampleSignature()));
      await c.loadImage('/p.png');
      c.imageOptions.norm = NormPreset.custom;
      c.imageOptions.mean = '1, 2';
      expect(c.runBlocker, contains('Mean needs 1 or 3'));
      c.imageOptions.mean = '0';
      c.imageOptions.std = '0';
      expect(c.runBlocker, contains('Std cannot contain zero'));
      c.imageOptions.std = '1, 1, 1';
      c.imageOptions.scale = '-1';
      expect(c.runBlocker, contains('Scale'));
      c.imageOptions.scale = '0.0039215';
      expect(c.runBlocker, isNull);
    });

    test('extra model inputs are filled with zeros', () async {
      final sig = ModelSignature.fromJson({
        'inputs': [
          {
            'name': 'img',
            'dtype': 'float32',
            'shape': [1, 3, 8, 8],
          },
          {
            'name': 'extra',
            'dtype': 'int64',
            'shape': [1],
          },
        ],
        'suggested_mode': 'image',
        'image': {
          'input': 'img',
          'layout': 'NCHW',
          'channels': 3,
          'height': 8,
          'width': 8,
        },
        'capabilities': {'image': true},
      });
      final c = await make(FakePlaygroundBackend(signature: sig));
      expect(c.buildOptions()['other_inputs'], {
        'extra': {'fill': 'zeros'},
      });
    });

    test('text mode', () async {
      final c = await make(
        FakePlaygroundBackend(signature: sampleSignature(suggested: 'text')),
      );
      expect(c.runBlocker, contains('Enter some text'));
      c.textOptions
        ..text = 'this movie was great'
        ..padding = TextPadding.maxLength
        ..maxLength = '64';
      expect(c.runBlocker, isNull);
      final o = c.buildOptions();
      expect(o['text'], 'this movie was great');
      expect(o['padding'], 'max_length');
      expect(o['max_length'], 64);
      expect(o.containsKey('token_ids'), isFalse);
      expect(o.containsKey('tokenizer_path'), isFalse);
      expect(o['other_inputs'], {
        'input': {'fill': 'zeros'},
      });
      c.textOptions.tokenizerPath = '/t/tokenizer.json';
      expect(c.buildOptions()['tokenizer_path'], '/t/tokenizer.json');
    });

    test(
      'text mode token ids bypass the tokenizer and are validated',
      () async {
        final c = await make(
          FakePlaygroundBackend(signature: sampleSignature(suggested: 'text')),
        );
        c.textOptions.tokenIds = '101 2023, 102';
        expect(c.runBlocker, isNull);
        expect(c.buildOptions()['token_ids'], [101, 2023, 102]);
        c.textOptions.tokenIds = '1, x';
        expect(c.runBlocker, contains('Token ids'));
        c.textOptions.tokenIds = '-4';
        expect(c.runBlocker, contains('Token ids'));
      },
    );

    test('text mode needs a tokenizer or ids; limits the text', () async {
      final sig = ModelSignature.fromJson({
        'inputs': [
          {
            'name': 'input_ids',
            'dtype': 'int64',
            'shape': ['batch', 'seq'],
          },
        ],
        'suggested_mode': 'text',
        'text': {'input_ids': 'input_ids'},
        'capabilities': {'text': true},
      });
      final c = await make(FakePlaygroundBackend(signature: sig));
      c.textOptions.text = 'hello';
      expect(c.runBlocker, contains('No tokenizer'));
      c.textOptions.tokenizerPath = '/t.json';
      expect(c.runBlocker, isNull);
      c.textOptions.text = 'x' * (1024 * 1024 + 1);
      expect(c.runBlocker, contains('1 MiB'));
    });

    test('tensors mode: fills, shapes, seed', () async {
      final c = await make(FakePlaygroundBackend(signature: tensorsOnly()));
      final o = c.tensorOptions!;
      expect(c.buildOptions(), {
        'inputs': {
          'x': {
            'fill': 'zeros',
            'shape': [1, 16],
          },
          'k': {'fill': 'zeros'},
        },
        'top_k': 5,
      });
      o.inputs[0]
        ..fill = FillKind.randomNormal
        ..seed = '7'
        ..dims[0] = '4';
      o.inputs[1]
        ..fill = FillKind.constant
        ..constant = '0.5';
      expect(c.buildOptions()['inputs'], {
        'x': {
          'fill': 'random_normal',
          'shape': [4, 16],
          'seed': 7,
        },
        'k': {'fill': 'constant', 'value': 0.5},
      });
      o.inputs[1]
        ..fill = FillKind.inline
        ..valuesJson = '[[1, 2, 3], [4, 5, 6]]';
      expect(c.runBlocker, isNull);
      expect(
        c.buildOptions()['inputs'],
        containsPair('k', {
          'fill': 'values',
          'values': [
            [1, 2, 3],
            [4, 5, 6],
          ],
        }),
      );
    });

    test('tensors mode rejects bad shapes, values and seeds', () async {
      final c = await make(FakePlaygroundBackend(signature: tensorsOnly()));
      final x = c.tensorOptions!.inputs[0];
      x.dims[0] = '';
      expect(c.runBlocker, contains('dimension 1'));
      x.dims[0] = '100000';
      x.dims[1] = '100000';
      expect(c.runBlocker, contains('256 MiB'));
      x.dims[1] = '16';
      x.dims[0] = '1';
      x.fill = FillKind.randomUniform;
      x.seed = 'q';
      expect(c.runBlocker, contains('seed'));
      x.fill = FillKind.constant;
      x.constant = 'abc';
      expect(c.runBlocker, contains('constant'));
      x.fill = FillKind.inline;
      x.valuesJson = '[1, 2';
      expect(c.runBlocker, contains('not valid JSON'));
      x.valuesJson = '5';
      expect(c.runBlocker, contains('must be a list'));
      x.valuesJson = '[[1], {"a": 1}]';
      expect(c.runBlocker, contains('only numbers'));
      x.valuesJson = '[${List.filled(1000001, '0').join(',')}]';
      expect(c.runBlocker, contains('1,000,000'));
    });
  });

  group('running', () {
    test('a run stores the result, history and selects it', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly());
      final c = await make(backend);
      await c.run();
      expect(c.running, isFalse);
      expect(c.result, isNotNull);
      expect(c.error, isNull);
      expect(backend.runs.single.mode, 'tensors');
      expect(backend.runs.single.provider, 'CPUExecutionProvider');
      expect(c.history.single.ok, isTrue);
      expect(c.history.single.headline, 'tabby cat 82.0%');
      expect(c.shownRunId, c.history.single.id);
    });

    test('image mode sends the picture bytes', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      expect(c.runBlocker, 'Choose an image first.');
      await c.run();
      expect(backend.runs, isEmpty);
      await c.loadImage('/pics/cat.png');
      expect(c.imageName, 'cat.png');
      await c.run();
      expect(backend.runs.single.mode, 'image');
      expect(backend.runs.single.image, kTinyPng);
    });

    test('a too-large or unreadable image is a plain problem', () async {
      final c = await make(
        FakePlaygroundBackend(signature: sampleSignature()),
        reader: (path, max) async => throw AppError(
          ErrorCode.invalidRequest,
          'The file is 30.0 MiB; the limit is 25.0 MiB.',
          component: 'playground',
        ),
      );
      await c.loadImage('/big.png');
      expect(c.imageBytes, isNull);
      expect(c.imageProblem, contains('30.0 MiB'));
      expect(c.runBlocker, 'Choose an image first.');
    });

    test('a worker error becomes an AppError in state and history', () async {
      final log = LogStore();
      final backend = FakePlaygroundBackend(signature: tensorsOnly())
        ..runError = fakeError(ErrorCode.invalidRequest, 'Input x is wrong.');
      final c = await make(backend, log: log);
      await c.run();
      expect(c.error!.message, 'Input x is wrong.');
      expect(c.error!.diagnosticId, isNotEmpty);
      expect(c.history.single.ok, isFalse);
      expect(log.lines.single, contains(c.error!.diagnosticId));
      // The next success clears the error.
      await c.run();
      expect(c.error, isNull);
      expect(c.history, hasLength(2));
    });

    test(
      'an unexpected exception is wrapped without leaking its text',
      () async {
        final backend = FakePlaygroundBackend(signature: tensorsOnly());
        final c = await make(backend);
        backend.holdRuns = true;
        final future = c.run();
        backend.runs.single.completer.completeError(
          StateError('secret pixels'),
        );
        await future;
        expect(c.error!.code, ErrorCode.internalError);
        expect(c.error!.message, isNot(contains('secret')));
        expect(c.error!.details, 'StateError');
      },
    );

    test('cancel stops waiting and a late result is discarded', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly())
        ..holdRuns = true;
      final c = await make(backend);
      final future = c.run();
      await Future<void>.delayed(Duration.zero);
      expect(c.running, isTrue);
      c.cancel();
      expect(c.running, isFalse);
      expect(c.notice, contains('cancelled'));
      await Future<void>.delayed(Duration.zero);
      expect(backend.runs.single.cancelled, isTrue);
      backend.runs.single.completer.complete(sampleResult());
      await future;
      expect(c.result, isNull);
      expect(c.history, isEmpty);
    });

    test('a stale result does not overwrite a newer run', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly())
        ..holdRuns = true;
      final c = await make(backend);
      final first = c.run();
      await Future<void>.delayed(Duration.zero);
      c.cancel();
      final second = c.run();
      await Future<void>.delayed(Duration.zero);
      expect(backend.runs, hasLength(2));
      backend.runs[1].completer.complete(sampleResult(tokens: true));
      await second;
      backend.runs[0].completer.complete(sampleResult());
      await first;
      expect(c.running, isFalse);
      expect(c.result!.tokens, isNotNull);
      expect(c.history, hasLength(1));
    });

    test('run is ignored while running or blocked', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly())
        ..holdRuns = true;
      final c = await make(backend);
      final future = c.run();
      await Future<void>.delayed(Duration.zero);
      await c.run();
      expect(backend.runs, hasLength(1));
      backend.runs.single.completer.complete(sampleResult());
      await future;
    });

    test('history keeps the last 20 runs, newest first', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly());
      final c = await make(backend);
      for (var i = 0; i < 25; i++) {
        await c.run();
      }
      expect(c.history, hasLength(20));
      expect(c.history.first.id, 25);
      expect(c.history.last.id, 6);
      c.showRun(c.history.last);
      expect(c.shownRunId, 6);
      expect(c.result, same(c.history.last.result));
      c.clearHistory();
      expect(c.history, isEmpty);
    });

    test('disposing mid-run does not throw or notify', () async {
      final backend = FakePlaygroundBackend(signature: tensorsOnly())
        ..holdRuns = true;
      final c = PlaygroundController(
        backend: backend,
        modelPath: '/m.onnx',
        modelName: 'm',
      );
      await c.load();
      final future = c.run();
      await Future<void>.delayed(Duration.zero);
      c.dispose();
      backend.runs.single.completer.complete(sampleResult());
      await future;
    });
  });

  group('camera', () {
    test('listing never starts the stream', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      expect(backend.cameraListCalls, 1);
      expect(c.selectedCamera, 0);
      expect(c.cameraStatus, CameraStatus.idle);
      expect(backend.cameraStarts, isEmpty);
    });

    test('start, frames, fps, stop cancels the stream', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.maxFps = '12';
      c.startCamera();
      expect(c.cameraStatus, CameraStatus.streaming);
      final start = backend.cameraStarts.single;
      expect(start['camera_index'], 0);
      expect(start['max_fps'], 12.0);
      expect((start['options']! as Map)['input'], 'input');

      backend.cameraController!
        ..add(sampleFrame(1000, total: 20))
        ..add(sampleFrame(1100, total: 22))
        ..add(sampleFrame(1200, total: 25));
      await Future<void>.delayed(Duration.zero);
      final live = c.live.value;
      expect(live.frames, 3);
      expect(live.jpeg, isNotNull);
      expect(live.latencyMs, 25);
      expect(live.fps, closeTo(10, 0.001));
      expect(live.predictions.single.topK.first.label, 'tabby cat');

      await c.stopCamera();
      expect(c.cameraStatus, CameraStatus.idle);
      expect(backend.cameraCancels, 1);
      // Frames after stopping change nothing.
      expect(backend.cameraController!.hasListener, isFalse);
    });

    test(
      'a failed frame keeps the last good one and reports the error',
      () async {
        final backend = FakePlaygroundBackend(signature: sampleSignature());
        final c = await make(backend);
        c.setMode(PlaygroundMode.camera);
        await Future<void>.delayed(Duration.zero);
        c.startCamera();
        backend.cameraController!
          ..add(sampleFrame(1000))
          ..add(
            CameraFrameResult(
              jpeg: Uint8List(0),
              provider: '',
              timings: const Timings(),
              predictions: [],
              timestampMs: 1100,
              error: 'decode failed',
            ),
          );
        await Future<void>.delayed(Duration.zero);
        expect(c.cameraStatus, CameraStatus.streaming);
        expect(c.live.value.frameError, 'decode failed');
        expect(c.live.value.jpeg, isNotNull);
      },
    );

    test('leaving camera mode stops the stream', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.startCamera();
      c.setMode(PlaygroundMode.text);
      await Future<void>.delayed(Duration.zero);
      expect(c.cameraStatus, CameraStatus.idle);
      expect(backend.cameraCancels, 1);
    });

    test('disposing (tab close) stops the stream', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = PlaygroundController(
        backend: backend,
        modelPath: '/m.onnx',
        modelName: 'm',
      );
      await c.load();
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.startCamera();
      c.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(backend.cameraCancels, 1);
    });

    test('a stream error ends streaming with an AppError', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.startCamera();
      backend.cameraController!.addError(
        fakeError(ErrorCode.deviceUnavailable, 'The camera is in use.'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.cameraStatus, CameraStatus.idle);
      expect(c.cameraError!.message, 'The camera is in use.');
      expect(c.cameraError!.diagnosticId, isNotEmpty);
    });

    test('a stream that ends by itself is reported', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.startCamera();
      await backend.cameraController!.close();
      await Future<void>.delayed(Duration.zero);
      expect(c.cameraStatus, CameraStatus.idle);
      expect(c.cameraError, isNotNull);
    });

    test('no camera, or a problem, blocks starting', () async {
      final backend = FakePlaygroundBackend(
        signature: sampleSignature(),
        cameras: const CameraList(
          cameras: [],
          problem: 'Camera access was denied.',
        ),
      );
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      expect(c.cameraBlocker, 'Camera access was denied.');
      c.startCamera();
      expect(backend.cameraStarts, isEmpty);
    });

    test('frame rate is bounded', () async {
      final c = await make(FakePlaygroundBackend(signature: sampleSignature()));
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      c.maxFps = '60';
      expect(c.cameraBlocker, contains('between 1 and 30'));
      c.maxFps = '30';
      expect(c.cameraBlocker, isNull);
    });

    test('a failing camera list is an error with a diagnostic id', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature())
        ..cameraListError = fakeError(ErrorCode.dependencyMissing, 'no opencv');
      final c = await make(backend);
      c.setMode(PlaygroundMode.camera);
      await Future<void>.delayed(Duration.zero);
      expect(c.cameraError!.message, 'no opencv');
    });
  });

  group('how it was left', () {
    test('the input kind and provider come back', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = PlaygroundController(
        backend: backend,
        modelPath: '/models/resnet.onnx',
        modelName: 'resnet.onnx',
        saved: const PlaygroundSaved(
          mode: 'tensors',
          provider: 'CoreMLExecutionProvider',
        ),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.mode, PlaygroundMode.tensors);
      expect(c.provider, 'CoreMLExecutionProvider');
      expect(c.snapshot().mode, 'tensors');
    });

    test('a mode or provider the model cannot do is ignored', () async {
      final backend = FakePlaygroundBackend(
        signature: sampleSignature(text: false),
      );
      final c = PlaygroundController(
        backend: backend,
        modelPath: '/models/resnet.onnx',
        modelName: 'resnet.onnx',
        saved: const PlaygroundSaved(
          mode: 'text',
          provider: 'NoSuchExecutionProvider',
        ),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.mode, isNot(PlaygroundMode.text));
      expect(c.provider, 'CPUExecutionProvider');
    });

    test('the camera is never come back to', () async {
      final backend = FakePlaygroundBackend(signature: sampleSignature());
      final c = PlaygroundController(
        backend: backend,
        modelPath: '/models/resnet.onnx',
        modelName: 'resnet.onnx',
        saved: const PlaygroundSaved(mode: 'camera'),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.mode, isNot(PlaygroundMode.camera));
      c.setMode(PlaygroundMode.camera);
      expect(c.snapshot().mode, isNull);
    });
  });
}
