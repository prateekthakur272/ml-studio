import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart';

PictureListing listing(Map<String, String?> pictures, {String? problem}) =>
    PictureListing(
      pictures: [for (final e in pictures.entries) PictureRef(e.key, e.value)],
      found: pictures.length,
      classes: pictures.values.whereType<String>().toSet().length,
      problem: problem,
    );

Future<PlaygroundController> make(
  FakePlaygroundBackend backend,
  PictureListing Function(String, int) lister, {
  List<String>? reads,
}) async {
  final c = PlaygroundController(
    backend: backend,
    modelPath: '/models/resnet.onnx',
    modelName: 'resnet.onnx',
    readBytes: (path, max) async {
      reads?.add(path);
      if (path.contains('broken')) throw StateError('unreadable');
      return kTinyPng;
    },
    readLabels: (path) async => ['x'],
    listPictures: (folder, limit) async => lister(folder, limit),
  );
  addTearDown(c.dispose);
  await c.load();
  c.setMode(PlaygroundMode.image);
  return c;
}

InferenceResult answers(List<(String, double)> ranked) =>
    InferenceResult.fromJson({
      'provider': 'CPUExecutionProvider',
      'timings_ms': {'total': 7.0, 'inference': 5.0},
      'predictions': [
        {
          'output': 'logits',
          'kind': 'classification',
          'top_k': [
            for (final (i, r) in ranked.indexed)
              {'index': i, 'label': r.$1, 'score': r.$2},
          ],
        },
      ],
    });

void main() {
  late FakePlaygroundBackend backend;

  setUp(() {
    backend = FakePlaygroundBackend(signature: sampleSignature());
  });

  test(
    'only pictures can be batched, from a chosen non-empty folder',
    () async {
      final c = await make(backend, (f, n) => listing({'/d/a.png': 'cat'}));
      c.setMode(PlaygroundMode.tensors);
      expect(c.batch.blocker, contains('Vision'));
      c.setMode(PlaygroundMode.image);
      expect(c.batch.blocker, 'Choose a folder of pictures.');
      await c.batch.chooseFolder('/d');
      expect(c.batch.blocker, isNull);
      c.batch.setLimit('0');
      expect(c.batch.blocker, contains('Pictures to run'));
    },
  );

  test('an empty folder and an unreadable folder say so', () async {
    var empty = true;
    final c = await make(
      backend,
      (f, n) => empty
          ? listing({})
          : listing({}, problem: 'That folder does not exist.'),
    );
    await c.batch.chooseFolder('/d');
    expect(c.batch.blocker, contains('holds no pictures'));
    empty = false;
    await c.batch.chooseFolder('/e');
    expect(c.batch.blocker, 'That folder does not exist.');
  });

  test('each picture is read and run, and scored against its folder', () async {
    final reads = <String>[];
    final c = await make(
      backend,
      (f, n) => listing({
        '/d/cat/1.png': 'cat',
        '/d/cat/2.png': 'cat',
        '/d/dog/1.png': 'dog',
      }),
      reads: reads,
    );
    await c.batch.chooseFolder('/d');
    var n = 0;
    // The fake answers every run the same, so vary it by call.
    backend.result = answers([('cat', 0.9), ('dog', 0.1)]);
    await c.batch.start();
    expect(reads, ['/d/cat/1.png', '/d/cat/2.png', '/d/dog/1.png']);
    expect(backend.runs, hasLength(3));
    expect(backend.runs.every((r) => r.mode == 'image'), isTrue);
    expect(backend.runs.every((r) => r.image != null), isTrue);
    final r = c.batch.report!;
    expect(r.total, 3);
    expect(r.correct, 2, reason: 'the dog was called a cat');
    expect(r.accuracy, closeTo(2 / 3, 1e-12));
    expect(c.batch.running, isFalse);
    expect(c.batch.took, isNotNull);
    n++;
    expect(n, 1);
  });

  test('a picture that cannot be read is an error row, not the end', () async {
    final c = await make(
      backend,
      (f, n) => listing({'/d/cat/broken.png': 'cat', '/d/cat/ok.png': 'cat'}),
    );
    await c.batch.chooseFolder('/d');
    backend.result = answers([('cat', 0.9)]);
    await c.batch.start();
    final r = c.batch.report!;
    expect(r.failed, 1);
    expect(r.correct, 1);
    expect(c.batch.items.first.outcome!.error, isNotNull);
  });

  test('the model options and provider are used for every picture', () async {
    final c = await make(
      backend,
      (f, n) => listing({'/d/a.png': null, '/d/b.png': null}),
    );
    c.setProvider('CoreMLExecutionProvider');
    await c.batch.chooseFolder('/d');
    backend.result = answers([('cat', 0.9)]);
    await c.batch.start();
    expect(backend.runs.map((r) => r.provider).toSet(), {
      'CoreMLExecutionProvider',
    });
    expect(backend.runs[0].options, c.buildOptions());
    expect(c.batch.report!.labelled, 0, reason: 'loose pictures have no class');
  });

  test(
    'cancel stops after the picture in flight and keeps the scores',
    () async {
      final c = await make(
        backend,
        (f, n) => listing({
          '/d/cat/1.png': 'cat',
          '/d/cat/2.png': 'cat',
          '/d/cat/3.png': 'cat',
        }),
      );
      await c.batch.chooseFolder('/d');
      backend.result = answers([('cat', 0.9)]);
      backend.holdRuns = true;
      final done = c.batch.start();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      backend.runs.first.completer.complete(backend.result);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      c.batch.cancel();
      // The real client ends a cancelled call at once; the fake is told to.
      final inFlight = backend.runs.last.completer;
      if (!inFlight.isCompleted) inFlight.complete(backend.result);
      await done;
      expect(c.batch.running, isFalse);
      expect(c.batch.notice, contains('Stopped after'));
      expect(c.batch.report!.total, lessThan(3));
      expect(backend.runs.length, lessThan(4));
    },
  );

  test('a detector gives box counts and no accuracy', () async {
    final c = await make(backend, (f, n) => listing({'/d/a.png': null}));
    await c.batch.chooseFolder('/d');
    backend.result = InferenceResult.fromJson({
      'provider': 'CPU',
      'timings_ms': {'total': 9.0},
      'predictions': [
        {
          'output': 'o',
          'kind': 'detection',
          'raw': false,
          'top_k': [],
          'boxes': [
            {
              'x': 0.1,
              'y': 0.1,
              'width': 0.2,
              'height': 0.2,
              'index': 0,
              'label': 'person',
              'score': 0.9,
            },
          ],
        },
      ],
    });
    await c.batch.start();
    expect(c.batch.detecting, isTrue);
    expect(c.batch.report!.accuracy, isNull);
  });

  test('the results leave as CSV, one row per picture', () async {
    final c = await make(backend, (f, n) => listing({'/d/cat/1,x.png': 'cat'}));
    await c.batch.chooseFolder('/d');
    backend.result = answers([('cat', 0.9)]);
    await c.batch.start();
    final lines = c.batch.toCsv().trim().split('\n');
    expect(lines, hasLength(2));
    expect(lines[1], startsWith('"/d/cat/1,x.png",cat,cat,0.90000,true'));
  });
}
