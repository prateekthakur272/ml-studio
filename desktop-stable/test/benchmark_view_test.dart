import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/features/playground/latency_charts.dart';
import 'package:ml_studio_desktop/features/playground/model_tool.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart';
import 'support.dart';

void main() {
  late FakePlaygroundBackend backend;
  late PlaygroundController controller;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend = FakePlaygroundBackend(signature: sampleSignature());
    controller = PlaygroundController(
      backend: backend,
      modelPath: '/models/resnet.onnx',
      modelName: 'resnet.onnx',
      readBytes: (path, max) async => kTinyPng,
      readLabels: (path) async => ['x'],
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        PlaygroundView(
          controller: controller,
          tool: ModelTool.benchmark,
          pickers: const PlaygroundPickers(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.setMode(PlaygroundMode.tensors);
    await tester.pumpAndSettle();
  }

  // The panel is the benchmark: there is nothing to open.
  Future<void> openBenchmark(WidgetTester tester) => tester.pumpAndSettle();

  testWidgets('the panel is only the benchmark', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('bench-start')), findsOneWidget);
    expect(find.text('No benchmark yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('bench-warmup')), findsOneWidget);
    // Nothing of the other panels: no run button, no history, no tab strip.
    expect(find.byKey(const ValueKey('provider')), findsNothing);
    expect(find.text('HISTORY'), findsNothing);
    expect(find.byKey(const ValueKey('compare-start')), findsNothing);
  });

  testWidgets('a bad setting disables Start and says why', (tester) async {
    await pump(tester);
    await openBenchmark(tester);
    await tester.enterText(find.byKey(const ValueKey('bench-iterations')), '0');
    await tester.pumpAndSettle();
    expect(find.textContaining('Timed runs: a whole number'), findsOneWidget);
    expect(
      tester.widget<Btn>(find.byKey(const ValueKey('bench-start'))).onClick,
      isNull,
    );
  });

  testWidgets('progress, then numbers and charts, then CSV copy', (
    tester,
  ) async {
    await pump(tester);
    await openBenchmark(tester);
    await tester.tap(find.byKey(const ValueKey('bench-start')));
    await tester.pump();
    final feed = backend.benchmarks.single.controller;
    feed.add(
      const BenchmarkEvent.progress(
        phase: BenchmarkPhase.measure,
        done: 3,
        total: 4,
        ms: 10,
      ),
    );
    await tester.pump();
    expect(find.text('timing 3/4'), findsOneWidget);
    expect(find.byKey(const ValueKey('bench-stop')), findsOneWidget);

    feed.add(BenchmarkEvent.done(sampleBenchmark()));
    await feed.close();
    await tester.pumpAndSettle();
    expect(find.text('done'), findsOneWidget);
    expect(find.text('p95'), findsWidgets);
    expect(find.text('12.5 ms'), findsOneWidget); // p95 = p50 + 2.5
    expect(find.byType(LatencyHistogramChart), findsOneWidget);
    expect(find.textContaining('The model alone'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('bench-copy')));
    await tester.pump();
    expect(copied, contains('resnet.onnx,CPUExecutionProvider,tensors'));
  });

  testWidgets('two providers are compared with a speed-up', (tester) async {
    await pump(tester);
    await openBenchmark(tester);
    controller.benchmark
      ..toggleProvider('CPUExecutionProvider')
      ..toggleProvider('CoreMLExecutionProvider');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bench-start')));
    await tester.pump();
    backend.benchmarks[0].controller
      ..add(BenchmarkEvent.done(sampleBenchmark(p50: 12)))
      ..close();
    await tester.pump();
    await tester.pump();
    backend.benchmarks[1].controller
      ..add(BenchmarkEvent.done(sampleBenchmark(p50: 4)))
      ..close();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bench-comparison')), findsOneWidget);
    expect(
      find.textContaining('CoreML is 3.00× faster than CPU'),
      findsOneWidget,
    );
  });

  testWidgets('a failed provider shows its message', (tester) async {
    await pump(tester);
    await openBenchmark(tester);
    await tester.tap(find.byKey(const ValueKey('bench-start')));
    await tester.pump();
    backend.benchmarks.single.controller.addError(
      fakeError(ErrorCode.internalError, 'The provider could not start.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('The provider could not start.'), findsOneWidget);
    expect(find.text('failed'), findsOneWidget);
  });

  testWidgets('camera input explains it cannot be benchmarked', (tester) async {
    await pump(tester);
    controller.setMode(PlaygroundMode.camera);
    await openBenchmark(tester);
    expect(find.text('Choose an input to benchmark'), findsOneWidget);
    expect(
      tester.widget<Btn>(find.byKey(const ValueKey('bench-start'))).onClick,
      isNull,
    );
  });
}
