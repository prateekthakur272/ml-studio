import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart';

Future<PlaygroundController> make(FakePlaygroundBackend backend) async {
  final c = PlaygroundController(
    backend: backend,
    modelPath: '/models/resnet.onnx',
    modelName: 'resnet.onnx',
    readBytes: (path, max) async => kTinyPng,
    readLabels: (path) async => ['a'],
  );
  addTearDown(c.dispose);
  await c.load();
  return c;
}

BenchmarkEvent progress(BenchmarkPhase phase, int done, int total, double ms) =>
    BenchmarkEvent.progress(phase: phase, done: done, total: total, ms: ms);

void main() {
  late FakePlaygroundBackend backend;
  late PlaygroundController c;

  setUp(() async {
    backend = FakePlaygroundBackend(signature: sampleSignature());
    c = await make(backend);
    c.setMode(PlaygroundMode.tensors);
  });

  test('camera input cannot be benchmarked and says what to do', () async {
    c.setMode(PlaygroundMode.camera);
    expect(c.benchmark.blocker, contains('camera'));
    await c.benchmark.start();
    expect(backend.benchmarks, isEmpty);
  });

  test('settings are checked before anything starts', () {
    c.benchmark.edit(() => c.benchmark.iterations = '0');
    expect(c.benchmark.blocker, contains('Timed runs'));
    c.benchmark.edit(() => c.benchmark.iterations = '50');
    c.benchmark.edit(() => c.benchmark.warmup = 'abc');
    expect(c.benchmark.blocker, contains('Warm-up'));
    c.benchmark.edit(() => c.benchmark.warmup = '2');
    c.benchmark.edit(() => c.benchmark.maxSeconds = '-1');
    expect(c.benchmark.blocker, contains('Time limit'));
    c.benchmark.edit(() => c.benchmark.maxSeconds = '');
    expect(c.benchmark.blocker, isNull);
  });

  test('the current input and settings are what get timed', () async {
    c.benchmark.edit(() {
      c.benchmark.warmup = '2';
      c.benchmark.iterations = '4';
      c.benchmark.maxSeconds = '3.5';
    });
    unawaited(c.benchmark.start());
    await Future<void>.delayed(Duration.zero);
    final call = backend.benchmarks.single;
    expect(call.mode, 'tensors');
    expect(call.provider, 'CPUExecutionProvider');
    expect(call.warmup, 2);
    expect(call.iterations, 4);
    expect(call.maxSeconds, 3.5);
    expect(call.options, c.buildOptions());
    expect(c.benchmark.running, isTrue);
    await call.controller.close();
  });

  test('progress is shown live and the summary is kept', () async {
    final done = c.benchmark.start();
    await Future<void>.delayed(Duration.zero);
    final feed = backend.benchmarks.single.controller;
    feed.add(progress(BenchmarkPhase.cold, 1, 1, 120));
    feed.add(progress(BenchmarkPhase.warmup, 1, 5, 11));
    feed.add(progress(BenchmarkPhase.measure, 1, 50, 10));
    feed.add(progress(BenchmarkPhase.measure, 2, 50, 12));
    await Future<void>.delayed(Duration.zero);
    final run = c.benchmark.runs.single;
    expect(run.phase, BenchmarkPhase.measure);
    expect(run.done, 2);
    expect(run.live, [10, 12]);
    feed.add(BenchmarkEvent.done(sampleBenchmark()));
    await feed.close();
    await done;
    expect(c.benchmark.running, isFalse);
    expect(run.summary!.latency.p50, 10);
    expect(run.finished, isTrue);
  });

  test(
    'providers are measured one after another, in the model order',
    () async {
      c.benchmark.toggleProvider('CoreMLExecutionProvider');
      c.benchmark.toggleProvider('CPUExecutionProvider');
      expect(c.benchmark.selected, [
        'CPUExecutionProvider',
        'CoreMLExecutionProvider',
      ]);
      final done = c.benchmark.start();
      await Future<void>.delayed(Duration.zero);
      expect(backend.benchmarks, hasLength(1));
      backend.benchmarks[0].controller
        ..add(BenchmarkEvent.done(sampleBenchmark(p50: 10)))
        ..close();
      await Future<void>.delayed(Duration.zero);
      expect(backend.benchmarks, hasLength(2));
      expect(backend.benchmarks[1].provider, 'CoreMLExecutionProvider');
      backend.benchmarks[1].controller
        ..add(BenchmarkEvent.done(sampleBenchmark(p50: 4)))
        ..close();
      await done;
      expect(c.benchmark.runs.map((r) => r.summary!.latency.p50), [10, 4]);
    },
  );

  test('one provider failing does not hide the others', () async {
    c.benchmark.toggleProvider('CPUExecutionProvider');
    c.benchmark.toggleProvider('CoreMLExecutionProvider');
    final done = c.benchmark.start();
    await Future<void>.delayed(Duration.zero);
    backend.benchmarks[0].controller.addError(
      fakeError(ErrorCode.internalError, 'CoreML could not start.'),
    );
    await Future<void>.delayed(Duration.zero);
    backend.benchmarks[1].controller
      ..add(BenchmarkEvent.done(sampleBenchmark()))
      ..close();
    await done;
    expect(c.benchmark.runs[0].error!.message, contains('CoreML'));
    expect(c.benchmark.runs[1].summary, isNotNull);
  });

  test('stop cancels the stream and keeps finished providers', () async {
    c.benchmark.toggleProvider('CPUExecutionProvider');
    c.benchmark.toggleProvider('CoreMLExecutionProvider');
    final done = c.benchmark.start();
    await Future<void>.delayed(Duration.zero);
    backend.benchmarks[0].controller
      ..add(BenchmarkEvent.done(sampleBenchmark()))
      ..close();
    await Future<void>.delayed(Duration.zero);
    c.benchmark.stop();
    await done;
    expect(backend.benchmarks[1].cancelled, isTrue);
    expect(c.benchmark.running, isFalse);
    expect(c.benchmark.runs[0].summary, isNotNull);
    expect(c.benchmark.runs[1].cancelled, isTrue);
    expect(backend.benchmarks, hasLength(2), reason: 'no third start');
  });

  test('the last session exports as CSV', () async {
    final done = c.benchmark.start();
    await Future<void>.delayed(Duration.zero);
    backend.benchmarks[0].controller
      ..add(BenchmarkEvent.done(sampleBenchmark(p50: 10)))
      ..close();
    await done;
    final lines = c.benchmark.toCsv().trim().split('\n');
    expect(lines, hasLength(2));
    expect(lines[0], startsWith('model,provider,mode'));
    expect(
      lines[1],
      startsWith('resnet.onnx,CPUExecutionProvider,tensors,2,4,120.000,10.000'),
    );
  });
}
