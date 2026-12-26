// Renders the playground's states with the real theme and fonts, to look at.
//
//   flutter test integration_test/playground_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/features/playground/chat_controller.dart';
import 'package:ml_studio_desktop/features/playground/chat_view.dart';
import 'package:ml_studio_desktop/features/playground/playground_controller.dart';
import 'package:ml_studio_desktop/features/playground/playground_files.dart';
import 'package:ml_studio_desktop/features/playground/playground_options.dart';
import 'package:ml_studio_desktop/features/playground/playground_view.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/fake_playground_backend.dart';
import '../test/support.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A 640x480 picture with something in it to draw boxes on.
Future<Uint8List> _picture([int width = 640, int height = 480]) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFB7D4E8),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, height * 0.69, width.toDouble(), height * 0.31),
    Paint()..color = const Color(0xFF7FA66B),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(width * 0.14, height * 0.31, width * 0.34, height * 0.52),
      const Radius.circular(18),
    ),
    Paint()..color = const Color(0xFFD9822B),
  );
  canvas.drawCircle(
    Offset(width * 0.73, height * 0.5),
    height * 0.18,
    Paint()..color = const Color(0xFF4B6FB5),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

InferenceResult _detections(InferenceResult base) => InferenceResult(
  provider: base.provider,
  timings: base.timings,
  inputs: base.inputs,
  outputs: base.outputs,
  notes: const ['Read as detection.'],
  tokens: null,
  predictions: [
    Prediction.fromJson({
      'output': 'output0',
      'kind': 'detection',
      'raw': true,
      'image_size': [640, 480],
      'boxes': [
        {
          'index': 16,
          'label': 'dog',
          'score': 0.91,
          'box': [0.14, 0.31, 0.49, 0.83],
        },
        {
          'index': 16,
          'label': 'dog',
          'score': 0.78,
          'box': [0.16, 0.33, 0.51, 0.85],
        },
        {
          'index': 0,
          'label': 'person',
          'score': 0.62,
          'box': [0.58, 0.14, 0.88, 0.66],
        },
        {
          'index': 41,
          'label': 'cup',
          'score': 0.18,
          'box': [0.05, 0.1, 0.2, 0.3],
        },
      ],
    }),
  ],
);

class _ChatBackend implements ChatBackend {
  @override
  Future<ModelSignature> describe(String path) async =>
      ModelSignature.fromJson({
        'model': {'name': 'tiny', 'path': path, 'size_bytes': 1},
        'suggested_mode': 'chat',
        'capabilities': {'chat': true},
        'llm': {
          'architecture': 'llama',
          'context_length': 4096,
          'has_chat_template': true,
        },
      });

  @override
  Stream<GenerationEvent> generate(
    String path,
    Map<String, Object?> request,
  ) async* {
    for (final word in 'A neural network learns patterns from examples. '.split(
      ' ',
    )) {
      yield GenerationEvent(text: '$word ');
    }
    yield const GenerationEvent(
      stats: GenerationStats(
        tokens: 9,
        finishReason: 'stop',
        tokensPerSecond: 42.1,
        firstTokenMs: 85,
      ),
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the playground, state by state', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=...');
    tester.view.physicalSize = const Size(1360, 860);
    tester.view.devicePixelRatio = 1;
    final boundary = GlobalKey();
    final picture = await _picture();
    final wide = await _picture(1280, 720);

    Future<void> show(Widget child) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: AppServicesScope(
            services: FakeServices().services,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
              theme: MlStudioTheme.makeTheme(false),
              darkTheme: MlStudioTheme.makeTheme(true),
              builder: (context, child) => PalScope(
                pal: MlStudioTheme.palFor(
                  Theme.of(context).brightness == Brightness.dark,
                ),
                child: child!,
              ),
              home: Scaffold(body: child),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    PlaygroundController controller(FakePlaygroundBackend backend) =>
        PlaygroundController(
          backend: backend,
          modelPath: '/models/yolov8n.onnx',
          modelName: 'yolov8n.onnx',
          readBytes: (path, max) async => picture,
          readLabels: (path) async => const [],
        );
    final pickers = PlaygroundPickers(
      pickImage: () async => '/Users/me/Pictures/street.png',
      pickLabels: () async => null,
      pickTokenizer: () async => null,
    );
    Future<void> openPlayground(PlaygroundController c) async {
      await show(
        PlaygroundView(
          key: ValueKey(c),
          controller: c,
          pickers: pickers,
          onOpenSettings: () {},
        ),
      );
    }

    // 1. Nothing chosen yet.
    final backend = FakePlaygroundBackend(
      signature: sampleSignature(detector: true),
      result: _detections(sampleResult()),
    );
    final c = controller(backend);
    await openPlayground(c);
    await shot('1-empty');

    // 2. A picture chosen.
    await c.loadImage('/Users/me/Pictures/street.png');
    await tester.pump(const Duration(milliseconds: 300));
    await shot('2-picture');

    // 3. After a run.
    await c.run();
    await tester.pump(const Duration(milliseconds: 300));
    await shot('3-result');

    // 3b. The settings at work: a lower threshold and no overlap limit.
    c.edit(() {
      c.detection.confidence = 0.1;
      c.detection.overlap = 0.95;
      c.detection.lineWidth = 3.5;
    });
    await tester.pump(const Duration(milliseconds: 300));
    await shot('3b-detection-settings');
    c.edit(c.detection.reset);

    // 4. Tensors mode and text mode.
    c.setMode(PlaygroundMode.tensors);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('4-tensors');
    c.setMode(PlaygroundMode.text);
    await tester.pump(const Duration(milliseconds: 300));
    await shot('5-text');
    c.dispose();

    // 5. A model that cannot be loaded.
    final broken = FakePlaygroundBackend(signature: sampleSignature());
    broken.describeError = AppError(
      ErrorCode.artifactCorrupt,
      'The model file is damaged.',
      component: 'worker',
    );
    final c2 = controller(broken);
    await openPlayground(c2);
    await tester.pump(const Duration(seconds: 2));
    await shot('6-error');
    c2.dispose();

    // 7. The camera: idle, live with boxes, live with a classification.
    CameraFrameResult frame(List<Object?> predictions) => CameraFrameResult(
      jpeg: wide,
      provider: 'CPUExecutionProvider',
      timings: const Timings(
        preprocess: 3.1,
        inference: 18.4,
        postprocess: 1.2,
        total: 22.7,
      ),
      predictions: [for (final p in predictions) Prediction.fromJson(p)],
      timestampMs: 1,
    );
    final camBackend = FakePlaygroundBackend(signature: sampleSignature());
    final cam = controller(camBackend);
    await openPlayground(cam);
    cam.setMode(PlaygroundMode.camera);
    await tester.pump(const Duration(seconds: 1));
    await shot('9-camera-idle');

    cam.startCamera();
    await tester.pump(const Duration(milliseconds: 300));
    camBackend.cameraController!.add(
      frame([
        {
          'output': 'output0',
          'kind': 'detection',
          'image_size': [1280, 720],
          'boxes': [
            {
              'index': 16,
              'label': 'dog',
              'score': 0.91,
              'box': [0.14, 0.31, 0.49, 0.83],
            },
            {
              'index': 0,
              'label': 'person',
              'score': 0.62,
              'box': [0.58, 0.14, 0.88, 0.66],
            },
          ],
        },
      ]),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await shot('10-camera-live-boxes');
    tester.view.physicalSize = const Size(1000, 1100);
    await tester.pump(const Duration(milliseconds: 500));
    await shot('10b-camera-tall-window');
    tester.view.physicalSize = const Size(1360, 860);
    await tester.pump(const Duration(milliseconds: 300));
    await cam.stopCamera();

    cam.startCamera();
    await tester.pump(const Duration(milliseconds: 300));
    camBackend.cameraController!.add(
      frame([
        {
          'output': 'logits',
          'kind': 'classification',
          'softmax_applied': true,
          'top_k': [
            {'index': 281, 'label': 'tabby cat', 'score': 0.82},
            {'index': 282, 'label': 'tiger cat', 'score': 0.09},
            {'index': 285, 'label': 'Egyptian cat', 'score': 0.04},
          ],
        },
      ]),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await shot('11-camera-live-classes');
    await cam.stopCamera();
    cam.dispose();

    final none = FakePlaygroundBackend(
      signature: sampleSignature(),
      cameras: const CameraList(
        cameras: [],
        problem:
            'Camera access was denied. Allow it in System Settings > Privacy '
            '& Security > Camera.',
      ),
    );
    final noCam = controller(none);
    await openPlayground(noCam);
    noCam.setMode(PlaygroundMode.camera);
    await tester.pump(const Duration(seconds: 1));
    await shot('12-camera-none');
    noCam.dispose();

    // 6. Chat.
    final chat = ChatController(
      backend: _ChatBackend(),
      modelPath: '/models/tiny.gguf',
      modelName: 'tinyllama-1.1b-q4.gguf',
    );
    await show(ChatView(controller: chat));
    await shot('7-chat-empty');
    await chat.send('Explain a neural network in one sentence.');
    await tester.pump(const Duration(milliseconds: 300));
    await shot('8-chat');
    chat.dispose();
  });
}
