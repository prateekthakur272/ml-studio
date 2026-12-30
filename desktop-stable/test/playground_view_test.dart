import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';

import 'fake_playground_backend.dart';

import 'package:ml_studio_desktop/features/media/media_models.dart';
import 'package:ml_studio_desktop/features/playground/detection_settings.dart';
import 'package:ml_studio_desktop/features/playground/detection_view.dart';
import 'package:ml_studio_desktop/features/playground/settings_store.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  late FakePlaygroundBackend backend;
  late FakeServices services;
  late PlaygroundController controller;
  var settingsOpened = 0;

  Future<void> pump(
    WidgetTester tester, {
    ModelSignature? signature,
    InferenceResult? result,
    Size size = const Size(1280, 800),
    void Function(MediaPicture)? onOpenMedia,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settingsOpened = 0;
    backend = FakePlaygroundBackend(
      signature: signature ?? sampleSignature(),
      result: result,
    );
    services = FakeServices();
    controller = PlaygroundController(
      backend: backend,
      modelPath: '/models/resnet.onnx',
      modelName: 'resnet.onnx',
      readBytes: (path, max) async => kTinyPng,
      readLabels: (path) async => ['x', 'y'],
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(
        services,
        PlaygroundView(
          controller: controller,
          pickers: PlaygroundPickers(
            pickImage: () async => '/pics/cat.png',
            pickLabels: () async => '/pics/labels.txt',
            pickTokenizer: () async => '/models/other/tokenizer.json',
          ),
          onOpenSettings: () => settingsOpened++,
          onOpenMedia: onOpenMedia,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Btn button(WidgetTester tester, String label) =>
      tester.widget<Btn>(find.widgetWithText(Btn, label).first);

  Future<void> tapButton(WidgetTester tester, String label) async {
    // The empty state repeats Start camera beside the panel's own button.
    final finder = find.widgetWithText(Btn, label).first;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('vision', () {
    testWidgets('starts in the suggested mode and explains a blocked Run', (
      tester,
    ) async {
      await pump(tester);
      expect(controller.mode, PlaygroundMode.image);
      expect(find.text('Choose image…'), findsOneWidget);
      expect(find.text('Choose an image first.'), findsOneWidget);
      expect(button(tester, 'Run').onClick, isNull);
      expect(find.textContaining('NCHW'), findsOneWidget);
      expect(find.text('No results yet'), findsOneWidget);
    });

    testWidgets('pick, run, and see the results', (tester) async {
      await pump(tester);
      await tapButton(tester, 'Choose image…');
      expect(find.byKey(const ValueKey('image-preview')), findsOneWidget);
      expect(find.textContaining('cat.png'), findsOneWidget);
      expect(button(tester, 'Run').onClick, isNotNull);

      await tapButton(tester, 'Run');
      final run = backend.runs.single;
      expect(run.mode, 'image');
      expect(run.image, kTinyPng);
      expect(run.options['normalize'], {'preset': 'imagenet'});

      // Top-k with score bars, timings and a tensor card.
      expect(find.text('tabby cat'), findsWidgets);
      expect(find.text('82.0%'), findsOneWidget);
      expect(find.text('softmax applied'), findsOneWidget);
      expect(find.text('7.0 ms'), findsWidgets);
      expect(find.textContaining('preprocess 1.2 ms'), findsOneWidget);
      // The tensors are details, folded away until asked for.
      expect(find.text('EXACT'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('fold-DETAILS')));
      await tester.pumpAndSettle();
      expect(find.text('EXACT'), findsOneWidget);
      expect(find.text('logits'), findsWidgets);
      expect(find.text('Copy values'), findsOneWidget);
      expect(find.textContaining('NaN'), findsWidgets);
      expect(find.textContaining('softmaxed'), findsOneWidget);
      expect(find.text('Inputs fed'), findsOneWidget);
      // History strip.
      expect(find.text('#1'), findsOneWidget);
    });

    testWidgets('a detector\'s boxes are drawn over the picture', (
      tester,
    ) async {
      final base = sampleResult();
      await pump(
        tester,
        size: const Size(1280, 2400),
        result: InferenceResult(
          provider: base.provider,
          timings: base.timings,
          inputs: base.inputs,
          outputs: base.outputs,
          notes: const [],
          tokens: null,
          predictions: [
            Prediction.fromJson({
              'output': 'output0',
              'kind': 'detection',
              'image_size': [1, 1],
              'boxes': [
                {
                  'index': 16,
                  'label': 'dog',
                  'score': 0.91,
                  'box': [0.1, 0.2, 0.6, 0.9],
                },
                {
                  'index': 0,
                  'label': 'person',
                  'score': 0.55,
                  'box': [0.5, 0.1, 0.9, 0.5],
                },
              ],
            }),
          ],
        ),
      );
      await tapButton(tester, 'Choose image…');
      await tapButton(tester, 'Run');

      expect(find.byType(DetectionView), findsOneWidget);
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byType(DetectionView),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as DetectionBoxPainter;
      expect(painter.boxes.map((b) => b.label), ['dog', 'person']);
      expect(find.text('Detections'), findsOneWidget);
      expect(find.text('91%'), findsOneWidget);
    });

    testWidgets(
      'the picture and what the model found on it open in the viewer',
      (tester) async {
        final base = sampleResult();
        MediaPicture? opened;
        await pump(
          tester,
          size: const Size(1280, 2400),
          onOpenMedia: (p) => opened = p,
          result: InferenceResult(
            provider: base.provider,
            timings: base.timings,
            inputs: base.inputs,
            outputs: base.outputs,
            notes: const [],
            tokens: null,
            predictions: [
              Prediction.fromJson({
                'output': 'output0',
                'kind': 'detection',
                'image_size': [1, 1],
                'boxes': [
                  {
                    'index': 16,
                    'label': 'dog',
                    'score': 0.91,
                    'box': [0.1, 0.2, 0.6, 0.9],
                  },
                ],
              }),
            ],
          ),
        );
        // Nothing to open before there is a result.
        expect(find.byKey(const ValueKey('open-in-viewer')), findsNothing);
        await tapButton(tester, 'Choose image…');
        await tapButton(tester, 'Run');
        await tester.tap(find.byKey(const ValueKey('open-in-viewer')));
        final picture = opened!;
        expect(picture.title, 'cat.png');
        expect(picture.subtitle, 'resnet.onnx');
        final image = await picture.load();
        expect(image.bytes, kTinyPng);
        expect(image.boxes.map((b) => b.label), ['dog']);
        expect(image.info['Model'], 'resnet.onnx');
      },
    );

    testWidgets('without a viewer to open it in there is no button', (
      tester,
    ) async {
      await pump(tester);
      await tapButton(tester, 'Choose image…');
      await tapButton(tester, 'Run');
      expect(find.byKey(const ValueKey('open-in-viewer')), findsNothing);
    });

    testWidgets('detection settings change the boxes at once', (tester) async {
      final base = sampleResult();
      await pump(
        tester,
        size: const Size(1280, 2400),
        result: InferenceResult(
          provider: base.provider,
          timings: base.timings,
          inputs: base.inputs,
          outputs: base.outputs,
          notes: const [],
          tokens: null,
          predictions: [
            Prediction.fromJson({
              'output': 'output0',
              'kind': 'detection',
              'raw': true,
              'image_size': [1, 1],
              'boxes': [
                {
                  'index': 1,
                  'label': 'dog',
                  'score': 0.9,
                  'box': [0.1, 0.1, 0.5, 0.5],
                },
                {
                  'index': 1,
                  'label': 'dog',
                  'score': 0.8,
                  'box': [0.12, 0.12, 0.52, 0.52],
                },
                {
                  'index': 0,
                  'label': 'person',
                  'score': 0.4,
                  'box': [0.6, 0.6, 0.9, 0.9],
                },
                {
                  'index': 2,
                  'label': 'cup',
                  'score': 0.1,
                  'box': [0.0, 0.8, 0.1, 0.9],
                },
              ],
            }),
          ],
        ),
      );
      expect(find.byKey(const ValueKey('box-confidence')), findsNothing);
      await tapButton(tester, 'Choose image…');
      await tapButton(tester, 'Run');

      List<String> drawn() =>
          (tester
                      .widget<CustomPaint>(
                        find.descendant(
                          of: find.byType(DetectionView),
                          matching: find.byType(CustomPaint),
                        ),
                      )
                      .painter!
                  as DetectionBoxPainter)
              .boxes
              .map((b) => b.label)
              .toList();

      // The settings appear once a detector has answered. The second dog is
      // an overlap of the first; the cup is under the threshold.
      expect(find.byKey(const ValueKey('box-confidence')), findsOneWidget);
      expect(drawn(), ['dog', 'person']);
      controller.edit(() => controller.detection.confidence = 0.05);
      await tester.pumpAndSettle();
      expect(drawn(), ['dog', 'person', 'cup']);
      controller.edit(() => controller.detection.overlap = 1);
      await tester.pumpAndSettle();
      expect(drawn().length, 4);
      controller.edit(() => controller.detection.classes = {1});
      await tester.pumpAndSettle();
      expect(drawn(), ['dog', 'dog']);
      // Settings are applied here, not by asking the worker again.
      expect(backend.runs.length, 1);
      expect(
        backend.runs.single.options['detection'],
        containsPair('raw', true),
      );
    });

    testWidgets(
      'a detector shows its settings from the start, and they can be typed',
      (tester) async {
        await pump(tester, signature: sampleSignature(detector: true));
        // No run yet: the settings are there to be set before it.
        expect(find.byKey(const ValueKey('box-confidence')), findsOneWidget);

        final field = find.descendant(
          of: find.byKey(const ValueKey('Confidence threshold-field')),
          matching: find.byType(TextField),
        );
        await tester.enterText(field, '37');
        await tester.pump();
        expect(controller.detection.confidence, closeTo(0.37, 1e-9));
        await tester.enterText(field, '250');
        await tester.pump();
        expect(controller.detection.confidence, 1.0);
        await tester.enterText(field, '0');
        await tester.pump();
        expect(controller.detection.confidence, DetectionSettings.floor);

        // Typing a half-finished number does not fight the typist.
        await tester.enterText(field, '12.');
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '12.');
        expect(controller.detection.confidence, closeTo(0.12, 1e-9));

        // The slider moves the box.
        controller.edit(() => controller.detection.overlap = 0.8);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(const ValueKey('NMS overlap limit-field')),
                  matching: find.byType(TextField),
                ),
              )
              .controller!
              .text,
          '80',
        );
      },
    );

    testWidgets('what was set for a model is there next time', (tester) async {
      final folder = Directory.systemTemp.createTempSync('mls-pg');
      addTearDown(() => folder.deleteSync(recursive: true));
      final store = FileSettingsStore('${folder.path}/playground.json');
      PlaygroundController open() => PlaygroundController(
        backend: FakePlaygroundBackend(
          signature: sampleSignature(detector: true),
        ),
        modelPath: '/models/yolo.onnx',
        modelName: 'yolo.onnx',
        settings: store,
        settingsKey: 'artifact-1',
        readBytes: (path, max) async => kTinyPng,
        readLabels: (path) async => const [],
      );

      final first = open();
      await first.load();
      first.edit(() {
        first.detection.confidence = 0.55;
        first.detection.agnostic = true;
        first.detection.classes = {2};
      });
      first.dispose();

      final second = open();
      await second.load();
      expect(second.detection.confidence, 0.55);
      expect(second.detection.agnostic, isTrue);
      expect(second.detection.classes, {2});
      second.dispose();
    });

    testWidgets('dynamic sizes need height and width', (tester) async {
      await pump(tester, signature: sampleSignature(dynamicSize: true));
      await tapButton(tester, 'Choose image…');
      expect(find.textContaining('accepts any size'), findsWidgets);
      expect(button(tester, 'Run').onClick, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('image-height')).last,
        '320',
      );
      await tester.enterText(
        find.byKey(const ValueKey('image-width')).last,
        '480',
      );
      await tester.pump();
      expect(button(tester, 'Run').onClick, isNotNull);
      await tapButton(tester, 'Run');
      expect(backend.runs.single.options['height'], 320);
      expect(backend.runs.single.options['width'], 480);
    });

    testWidgets('custom normalisation shows its fields', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('fold-PREPROCESSING')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('norm-mean')), findsNothing);
      controller.edit(() => controller.imageOptions.norm = NormPreset.custom);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('norm-mean')), findsOneWidget);
      expect(find.byKey(const ValueKey('norm-std')), findsOneWidget);
      expect(find.byKey(const ValueKey('norm-scale')), findsOneWidget);
    });

    testWidgets('a labels file is used', (tester) async {
      await pump(tester);
      await tapButton(tester, 'Choose labels file…');
      expect(find.textContaining('labels.txt: 2 labels'), findsOneWidget);
      expect(controller.imageOptions.labels!.labels, ['x', 'y']);
    });

    testWidgets('a failed run shows the message and a reference', (
      tester,
    ) async {
      await pump(tester);
      await controller.loadImage('/pics/cat.png');
      await tester.pump();
      backend.runError = fakeError(
        ErrorCode.invalidRequest,
        'The image could not be decoded.',
      );
      await tapButton(tester, 'Run');
      expect(find.text('The run failed'), findsOneWidget);
      expect(find.text('The image could not be decoded.'), findsOneWidget);
      expect(find.textContaining('ref '), findsOneWidget);
      expect(find.textContaining('Failed:'), findsOneWidget);
    });
  });

  group('availability', () {
    testWidgets('disabled modes are explained and cannot be selected', (
      tester,
    ) async {
      await pump(
        tester,
        signature: sampleSignature(camera: false, text: false),
      );
      expect(
        find.textContaining('Camera: The worker cannot use cameras'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Text: The worker cannot tokenize'),
        findsOneWidget,
      );
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(controller.mode, PlaygroundMode.image);
      await tester.tap(find.text('Tensors'));
      await tester.pumpAndSettle();
      expect(controller.mode, PlaygroundMode.tensors);
    });

    testWidgets('signature warnings are shown plainly', (tester) async {
      await pump(
        tester,
        signature: sampleSignature(
          warnings: ['Custom operators were skipped.'],
        ),
      );
      expect(find.text('Custom operators were skipped.'), findsOneWidget);
    });

    testWidgets('a missing worker explains and opens Settings', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      backend = FakePlaygroundBackend(signature: sampleSignature())
        ..describeError = AppError(
          ErrorCode.workerDisconnected,
          'The Python worker is not running. Start it in Settings, then try again.',
          component: 'playground',
        );
      controller = PlaygroundController(
        backend: backend,
        modelPath: '/m.onnx',
        modelName: 'm.onnx',
      );
      addTearDown(controller.dispose);
      var opened = 0;
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          PlaygroundView(
            controller: controller,
            onOpenSettings: () => opened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('The Python worker is not running'), findsOneWidget);
      expect(find.textContaining('Start it in Settings'), findsOneWidget);
      await tester.tap(find.text('Open Settings'));
      expect(opened, 1);
      // Retry works once the worker is up.
      backend.describeError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Choose image…'), findsOneWidget);
    });

    testWidgets('missing onnxruntime is explained', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      backend = FakePlaygroundBackend(signature: sampleSignature())
        ..describeError = AppError(
          ErrorCode.dependencyMissing,
          'The worker cannot run models because onnxruntime is not installed.',
          component: 'playground',
        );
      controller = PlaygroundController(
        backend: backend,
        modelPath: '/m.onnx',
        modelName: 'm.onnx',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          PlaygroundView(controller: controller, onOpenSettings: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('The worker cannot run models yet'), findsOneWidget);
      expect(find.textContaining('onnxruntime'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
    });
  });

  group('running', () {
    testWidgets('Run becomes Cancel, and cancelling discards the answer', (
      tester,
    ) async {
      await pump(tester, signature: sampleSignature(suggested: 'tensors'));
      backend.holdRuns = true;
      await tapButton(tester, 'Run');
      expect(find.text('Running…'), findsWidgets);
      expect(find.widgetWithText(Btn, 'Run'), findsNothing);
      expect(find.widgetWithText(Btn, 'Cancel'), findsWidgets);
      await tester.tap(find.widgetWithText(Btn, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Btn, 'Run'), findsOneWidget);
      expect(find.text('The run was cancelled.'), findsOneWidget);
      backend.runs.single.completer.complete(sampleResult());
      await tester.pumpAndSettle();
      expect(find.text('tabby cat'), findsNothing);
    });

    testWidgets('Cmd+Enter and Ctrl+Enter run', (tester) async {
      await pump(tester, signature: sampleSignature(suggested: 'tensors'));
      expect(backend.runs, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(backend.runs, hasLength(1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(backend.runs, hasLength(2));
    });

    testWidgets('the shortcut works from inside a text field', (tester) async {
      await pump(tester, signature: sampleSignature(suggested: 'text'));
      await tester.enterText(
        find.byKey(const ValueKey('text-main')),
        'great movie',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(backend.runs.single.options['text'], 'great movie');
    });

    testWidgets('the shortcut does nothing while Run is blocked', (
      tester,
    ) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(backend.runs, isEmpty);
    });

    testWidgets('history lists runs and re-shows an earlier one', (
      tester,
    ) async {
      await pump(tester, signature: sampleSignature(suggested: 'tensors'));
      await tapButton(tester, 'Run');
      backend.result = sampleResult(tokens: true);
      await tapButton(tester, 'Run');
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('Tokens'), findsOneWidget);
      await tester.tap(find.text('#1'));
      await tester.pumpAndSettle();
      expect(find.text('Tokens'), findsNothing);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Runs appear here with their timings.'), findsOneWidget);
    });

    testWidgets('copy values puts the shown values on the clipboard', (
      tester,
    ) async {
      await pump(tester, signature: sampleSignature(suggested: 'tensors'));
      await tapButton(tester, 'Run');
      await tester.tap(find.byKey(const ValueKey('fold-DETAILS')));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Copy values');
      final copied = jsonDecode(services.copied.single) as List<Object?>;
      expect(copied.first, 0.1);
      expect(copied[3], 'nan');
      expect(copied[6], 'inf');
    });

    testWidgets('the provider choice is sent', (tester) async {
      await pump(tester, signature: sampleSignature(suggested: 'tensors'));
      controller.setProvider('CoreMLExecutionProvider');
      await tester.pump();
      await tapButton(tester, 'Run');
      expect(backend.runs.single.provider, 'CoreMLExecutionProvider');
    });
  });

  group('text', () {
    testWidgets('runs text and shows tokens and predictions', (tester) async {
      await pump(
        tester,
        signature: sampleSignature(suggested: 'text'),
        result: sampleResult(tokens: true),
      );
      expect(controller.mode, PlaygroundMode.text);
      expect(find.text('Enter some text or token ids.'), findsOneWidget);
      expect(button(tester, 'Run').onClick, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('text-main')),
        'this movie was great',
      );
      await tester.pump();
      await tapButton(tester, 'Run');
      final run = backend.runs.single;
      expect(run.mode, 'text');
      expect(run.options['text'], 'this movie was great');
      expect(run.options['max_length'], 128);
      expect(find.text('Tokens'), findsOneWidget);
      expect(find.text('[CLS]'), findsOneWidget);
      expect(find.text('101'), findsOneWidget);
      expect(find.text('tabby cat'), findsWidgets);
    });

    testWidgets('token ids bypass the tokenizer; tokenizer can be chosen', (
      tester,
    ) async {
      await pump(tester, signature: sampleSignature(suggested: 'text'));
      await tapButton(tester, 'Choose tokenizer.json…');
      expect(find.text('tokenizer.json'), findsWidgets);
      expect(
        controller.textOptions.tokenizerPath,
        '/models/other/tokenizer.json',
      );
      await tester.enterText(
        find.byKey(const ValueKey('text-token-ids')),
        '101, 2023, 102',
      );
      await tester.pump();
      expect(
        find.text('Token ids are set, so the text is ignored.'),
        findsOneWidget,
      );
      await tapButton(tester, 'Run');
      expect(backend.runs.single.options['token_ids'], [101, 2023, 102]);
    });
  });

  group('tensors', () {
    ModelSignature dynamicModel() => ModelSignature.fromJson({
      'inputs': [
        {
          'name': 'x',
          'dtype': 'float32',
          'shape': ['batch', 16],
        },
        {
          'name': 'ids',
          'dtype': 'int64',
          'shape': [1, 3],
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

    testWidgets('an editor card per input with shape fields', (tester) async {
      await pump(tester, signature: dynamicModel());
      expect(controller.mode, PlaygroundMode.tensors);
      expect(find.text('x'), findsOneWidget);
      expect(find.text('ids'), findsOneWidget);
      expect(find.text('[batch, 16]'), findsOneWidget);
      expect(find.byKey(const ValueKey('dim-x-0')), findsOneWidget);
      // Fixed dimensions are shown but cannot be edited.
      final fixed = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('dim-x-1')),
          matching: find.byType(TextField),
        ),
      );
      expect(fixed.enabled, isFalse);
      // The fixed-shape input needs no shape fields.
      expect(find.byKey(const ValueKey('dim-ids-0')), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('dim-x-0')), '4');
      controller.edit(() {
        controller.tensorOptions!.inputs[0].fill = FillKind.randomNormal;
        controller.tensorOptions!.inputs[0].seed = '3';
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('seed-x')), findsOneWidget);
      await tapButton(tester, 'Run');
      expect(backend.runs.single.mode, 'tensors');
      expect(backend.runs.single.options['inputs'], {
        'x': {
          'fill': 'random_normal',
          'shape': [4, 16],
          'seed': 3,
        },
        'ids': {'fill': 'zeros'},
      });
    });

    testWidgets('invalid values explain themselves and block Run', (
      tester,
    ) async {
      await pump(tester, signature: dynamicModel());
      controller.edit(() {
        controller.tensorOptions!.inputs[1]
          ..fill = FillKind.inline
          ..valuesJson = '[1, 2';
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('not valid JSON'), findsOneWidget);
      expect(button(tester, 'Run').onClick, isNull);
    });
  });

  group('camera', () {
    testWidgets('lists cameras, never auto-starts, starts and stops on click', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(backend.cameraListCalls, 1);
      expect(backend.cameraStarts, isEmpty);
      expect(find.text('The camera is off'), findsOneWidget);
      expect(find.textContaining('FaceTime HD Camera'), findsWidgets);
      expect(
        find.text('Frames stay on this computer and are not saved.'),
        findsWidgets,
      );
      expect(
        find.text('Nothing starts until you press Start camera.'),
        findsOneWidget,
      );

      await tapButton(tester, 'Start camera');
      expect(backend.cameraStarts, hasLength(1));
      expect(find.text('Stop camera'), findsOneWidget);
      expect(find.text('Waiting for the first frame…'), findsOneWidget);

      backend.cameraController!
        ..add(sampleFrame(1000, total: 18))
        ..add(sampleFrame(1100, total: 20));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('camera-frame')), findsOneWidget);
      expect(find.text('tabby cat'), findsOneWidget);
      expect(find.text('10.0 fps'), findsOneWidget);
      expect(find.text('20.0 ms'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);

      // Another frame keeps the same image widget: no flicker.
      final image = tester.widget<Image>(
        find.byKey(const ValueKey('camera-frame')),
      );
      expect(image.gaplessPlayback, isTrue);

      await tapButton(tester, 'Stop camera');
      expect(backend.cameraCancels, 1);
      expect(find.text('Start camera'), findsOneWidget);
    });

    testWidgets('closing the tab while streaming cancels the stream', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Start camera');
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      await tester.pump();
      expect(backend.cameraCancels, 1);
    });

    testWidgets('shows the worker problem when no camera can be used', (
      tester,
    ) async {
      await pump(tester);
      backend.cameras = const CameraList(
        cameras: [],
        problem:
            'Camera access was denied. Allow it in System Settings > '
            'Privacy & Security > Camera',
      );
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(find.text('No camera can be used'), findsOneWidget);
      expect(find.textContaining('Camera access was denied'), findsWidgets);
      expect(button(tester, 'Start camera').onClick, isNull);
      expect(find.text('Open Settings'), findsOneWidget);
      // Look again after the user fixes the permission.
      backend.cameras = const CameraList(
        cameras: [CameraDevice(index: 1, name: 'USB Camera')],
        problem: '',
      );
      await tester.tap(find.text('Look again'));
      await tester.pumpAndSettle();
      expect(find.text('The camera is off'), findsOneWidget);
      expect(controller.selectedCamera, 1);
    });

    testWidgets('a stream error is explained with a reference', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Start camera');
      backend.cameraController!.addError(
        fakeError(ErrorCode.deviceUnavailable, 'The camera is in use.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('The camera could not be used'), findsOneWidget);
      expect(find.text('The camera is in use.'), findsOneWidget);
      expect(find.textContaining('ref '), findsOneWidget);
    });
  });
}
