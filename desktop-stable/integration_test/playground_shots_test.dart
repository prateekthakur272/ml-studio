// Renders the Playground with sample data, to look at.
//
//   ML_STUDIO_BUNDLE=0 flutter test integration_test/playground_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/features/playground/model_tool.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/fake_playground_backend.dart';
import '../test/support.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('playground screens', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=…');
    Directory(_dir).createSync(recursive: true);
    final boundary = GlobalKey();
    final backend = FakePlaygroundBackend(signature: sampleSignature());
    final controller = PlaygroundController(
      backend: backend,
      modelPath: '/models/resnet.onnx',
      modelName: 'resnet.onnx',
      readBytes: (path, max) async => kTinyPng,
      readLabels: (path) async => ['x'],
      siblingModels: () => [
        (name: 'resnet-int8.onnx', path: '/models/int8.onnx'),
      ],
    );
    addTearDown(controller.dispose);
    final services = FakeServices();
    final pal = MlStudioTheme.palFor(_dark);
    final tool = ValueNotifier(ModelTool.playground);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: PalScope(
          pal: pal,
          child: Theme(
            data: MlStudioTheme.makeTheme(_dark),
            child: AppServicesScope(
              services: services.services,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: MlStudioTheme.makeTheme(_dark),
                home: Scaffold(
                  body: ValueListenableBuilder<ModelTool>(
                    valueListenable: tool,
                    builder: (context, t, _) => PlaygroundView(
                      key: ValueKey(t),
                      controller: controller,
                      tool: t,
                      pickers: const PlaygroundPickers(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 400));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    controller.setMode(PlaygroundMode.tensors);
    await tester.pumpAndSettle();
    await controller.run();
    await tester.pumpAndSettle();
    await shot('p1-run');

    tool.value = ModelTool.benchmark;
    await tester.pumpAndSettle();
    await shot('p2-benchmark-empty');

    controller.benchmark
      ..toggleProvider('CPUExecutionProvider')
      ..toggleProvider('CoreMLExecutionProvider');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bench-start')));
    await tester.pump();
    final first = backend.benchmarks[0].controller;
    for (var i = 1; i <= 12; i++) {
      first.add(
        BenchmarkEvent.progress(
          phase: BenchmarkPhase.measure,
          done: i,
          total: 50,
          ms: 10 + (i * 7 % 5).toDouble(),
        ),
      );
    }
    await tester.pump();
    await shot('p3-benchmark-running');
    first
      ..add(BenchmarkEvent.done(sampleBenchmark(iterations: 50, p50: 12)))
      ..close();
    await tester.pump();
    await tester.pump();
    backend.benchmarks[1].controller
      ..add(BenchmarkEvent.done(sampleBenchmark(iterations: 50, p50: 4)))
      ..close();
    await tester.pumpAndSettle();
    await shot('p4-benchmark-done');

    backend.resultsByPath['/models/resnet.onnx'] = resultWithRaw({
      'logits': [for (var i = 0; i < 100; i++) (i % 7) / 7],
    });
    backend.resultsByPath['/models/int8.onnx'] = resultWithRaw({
      'logits': [
        for (var i = 0; i < 100; i++) (i % 7) / 7 + (i == 42 ? 0.03 : 0),
      ],
    }, inferenceMs: 2);
    tool.value = ModelTool.compare;
    await tester.pumpAndSettle();
    await controller.compare.chooseOther('/models/int8.onnx');
    await tester.pumpAndSettle();
    await shot('p5-compare-setup');
    await tester.tap(find.byKey(const ValueKey('compare-start')));
    await tester.pumpAndSettle();
    await shot('p6-compare-done');
  });
}
