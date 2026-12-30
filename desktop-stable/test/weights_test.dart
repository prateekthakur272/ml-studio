import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser_controller.dart';
import 'package:ml_studio_desktop/features/models/weights_dialog.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';
import 'tensor_fakes.dart';

void main() {
  late FakeModelBackend backend;
  late ModelsController models;
  String? result;
  var opened = false;

  setUp(() {
    backend = FakeModelBackend();
    models = ModelsController(
      MemoryArtifacts(),
      WorkerManager(null),
      quietLog(),
      backend: backend,
    );
    result = null;
    opened = false;
  });

  Future<void> pumpDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              opened = true;
              result = await showDialog<String>(
                context: context,
                builder: (context) => WeightsDialog(
                  models: models,
                  projectRoot: '/work/pets',
                  source: '/work/pets/runs/r1/best.pt',
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  }

  testWidgets(
    'says nothing in the file runs, then makes the model with what was chosen',
    (tester) async {
      backend.onWeights = () async => '/work/pets/artifacts/models/best.onnx';
      await pumpDialog(tester);
      expect(find.textContaining('Nothing in the file runs'), findsOneWidget);
      expect(find.text('/work/pets/runs/r1/best.pt'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('weights-size')), '64');
      await tester.enterText(
        find.byKey(const ValueKey('weights-names')),
        'cat, dog ,',
      );
      await tester.tap(find.byKey(const ValueKey('weights-make')));
      await tester.pumpAndSettle();
      expect(result, '/work/pets/artifacts/models/best.onnx');
      expect(backend.weightsMade.single, {
        'source': '/work/pets/runs/r1/best.pt',
        'outputDir': '/work/pets/artifacts/models',
        'architecture': null,
        'classNames': ['cat', 'dog'],
        'imageSize': 64,
      });
    },
  );

  testWidgets(
    'a picture size that is not a size stops the button, and a failure is told in place',
    (tester) async {
      backend.onWeights = () async => throw AppError(
        ErrorCode.internalError,
        'These weights do not fit any model this app can build.',
        component: 'models',
      );
      await pumpDialog(tester);
      await tester.enterText(find.byKey(const ValueKey('weights-size')), '3');
      await tester.pump();
      final make = find.byKey(const ValueKey('weights-make'));
      await tester.tap(make);
      await tester.pumpAndSettle();
      expect(backend.weightsMade, isEmpty);
      await tester.enterText(find.byKey(const ValueKey('weights-size')), '224');
      await tester.pump();
      await tester.tap(make);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('do not fit any model this app can build'),
        findsOneWidget,
      );
      expect(result, isNull, reason: 'the dialog stays open to try again');
    },
  );

  testWidgets(
    'the tensor browser offers the action only when it is given one',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = TensorBrowserController(
        weightsIr(llm(layers: 2), format: 'pytorch'),
        FakeTensorSource(),
      );
      addTearDown(controller.dispose);
      var asked = 0;
      await tester.pumpWidget(
        withServices(FakeServices(), TensorBrowser(controller: controller)),
      );
      expect(find.byKey(const ValueKey('browser-make-runnable')), findsNothing);
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          TensorBrowser(controller: controller, onMakeRunnable: () => asked++),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('browser-make-runnable')));
      expect(asked, 1);
    },
  );
}
