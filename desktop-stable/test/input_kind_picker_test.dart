import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/playground/model_tool.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_desktop/features/playground/playground_widgets.dart';

import 'fake_playground_backend.dart';
import 'support.dart';

void main() {
  late FakePlaygroundBackend backend;
  late PlaygroundController controller;

  Future<void> pump(
    WidgetTester tester,
    ModelTool tool, {
    bool text = true,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend = FakePlaygroundBackend(signature: sampleSignature(text: text));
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
          tool: tool,
          pickers: const PlaygroundPickers(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final tool in ModelTool.values) {
    testWidgets(
      '${tool.label}: the picker is in the input pane, not the header',
      (tester) async {
        await pump(tester, tool);
        expect(find.byKey(const ValueKey('input-kind-picker')), findsOneWidget);
        expect(find.byType(Segmented<PlaygroundMode>), findsNothing);
        // Left of the results, and under the header.
        final picker = tester.getRect(
          find.byKey(const ValueKey('input-kind-picker')),
        );
        expect(picker.left, lessThan(450));
        expect(picker.top, greaterThan(40));
        for (final m in PlaygroundMode.values) {
          expect(find.byKey(ValueKey('kind-${m.name}')), findsOneWidget);
        }
      },
    );
  }

  testWidgets('choosing a kind changes the input', (tester) async {
    await pump(tester, ModelTool.playground);
    await tester.tap(find.byKey(const ValueKey('kind-tensors')));
    await tester.pumpAndSettle();
    expect(controller.mode, PlaygroundMode.tensors);
    await tester.tap(find.byKey(const ValueKey('kind-image')));
    await tester.pumpAndSettle();
    expect(controller.mode, PlaygroundMode.image);
  });

  testWidgets('a kind the model cannot take says why, under the picker', (
    tester,
  ) async {
    await pump(tester, ModelTool.playground, text: false);
    final reasons = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('input-kind-reasons')),
        matching: find.byType(Text),
      ),
    );
    expect(reasons.data, contains('Text: The worker cannot tokenize'));
    final before = controller.mode;
    await tester.tap(find.byKey(const ValueKey('kind-text')));
    await tester.pumpAndSettle();
    expect(controller.mode, before, reason: 'a dimmed kind is not chosen');
  });

  for (final tool in [ModelTool.benchmark, ModelTool.compare]) {
    testWidgets('${tool.label}: a camera cannot be chosen, and why', (
      tester,
    ) async {
      await pump(tester, tool);
      controller.setMode(PlaygroundMode.tensors);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('changes with every frame'),
        findsWidgets,
        reason: 'written under the picker',
      );
      await tester.tap(find.byKey(const ValueKey('kind-camera')));
      await tester.pumpAndSettle();
      expect(controller.mode, PlaygroundMode.tensors);
    });
  }

  testWidgets('the Playground does take a camera', (tester) async {
    await pump(tester, ModelTool.playground);
    await tester.tap(find.byKey(const ValueKey('kind-camera')));
    await tester.pumpAndSettle();
    expect(controller.mode, PlaygroundMode.camera);
  });

  testWidgets('the kind cannot change while a benchmark is running', (
    tester,
  ) async {
    await pump(tester, ModelTool.benchmark);
    controller.setMode(PlaygroundMode.tensors);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bench-start')));
    await tester.pump();
    expect(controller.benchmark.running, isTrue);
    await tester.tap(find.byKey(const ValueKey('kind-image')));
    await tester.pump();
    expect(controller.mode, PlaygroundMode.tensors);
    await backend.benchmarks.single.controller.close();
    await tester.pumpAndSettle();
  });
}
