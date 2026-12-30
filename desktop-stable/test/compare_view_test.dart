import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/features/playground/model_tool.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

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
      siblingModels: () => [(name: 'int8.onnx', path: '/models/int8.onnx')],
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        PlaygroundView(
          controller: controller,
          tool: ModelTool.compare,
          pickers: const PlaygroundPickers(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.setMode(PlaygroundMode.tensors);
    await tester.pumpAndSettle();
  }

  Btn start(WidgetTester tester) =>
      tester.widget<Btn>(find.byKey(const ValueKey('compare-start')));

  testWidgets('the same model on the same provider cannot be compared', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('No comparison yet'), findsOneWidget);
    expect(
      find.textContaining('same model on the same provider'),
      findsOneWidget,
    );
    expect(start(tester).onClick, isNull);
  });

  testWidgets('two providers that agree are reported as matching', (
    tester,
  ) async {
    await pump(tester);
    backend.result = resultWithRaw({
      'logits': [0.1, 0.7, 0.2],
    });
    controller.compare.setProviderB('CoreMLExecutionProvider');
    await tester.pumpAndSettle();
    expect(start(tester).onClick, isNotNull);
    await tester.tap(find.byKey(const ValueKey('compare-start')));
    await tester.pumpAndSettle();
    expect(find.text('The outputs match'), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-output-logits')), findsOneWidget);
    expect(find.textContaining('same top class (#1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-timing')), findsOneWidget);
  });

  testWidgets('a quantised model that differs shows where and by how much', (
    tester,
  ) async {
    await pump(tester);
    backend.resultsByPath['/models/resnet.onnx'] = resultWithRaw({
      'logits': [0.5, 0.4, 0.1],
    });
    backend.resultsByPath['/models/int8.onnx'] = resultWithRaw({
      'logits': [0.4, 0.5, 0.1],
    });
    await controller.compare.chooseOther('/models/int8.onnx');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('compare-start')));
    await tester.pumpAndSettle();
    expect(find.text('The outputs differ'), findsOneWidget);
    expect(find.text('differs'), findsOneWidget);
    expect(
      find.textContaining('top class differs: A picks #0, B picks #1'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Largest difference at element'),
      findsOneWidget,
    );
  });

  testWidgets('a result without whole outputs says what it can and cannot do', (
    tester,
  ) async {
    await pump(tester);
    controller.compare.setProviderB('CoreMLExecutionProvider');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('compare-start')));
    await tester.pumpAndSettle();
    expect(find.text('The outputs cannot be compared'), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-answers')), findsOneWidget);
  });

  testWidgets('a failure of run B is shown beside run A\'s timing', (
    tester,
  ) async {
    await pump(tester);
    await controller.compare.chooseOther('/models/int8.onnx');
    backend.errorsByPath['/models/int8.onnx'] = fakeError(
      ErrorCode.invalidRequest,
      'B has other inputs.',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('compare-start')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Run B failed: B has other inputs.'),
      findsOneWidget,
    );
    expect(find.textContaining('Run A finished in'), findsOneWidget);
  });
}
