// Renders the Settings and runtime screen in each worker state, to look at.
//
//   flutter test integration_test/settings_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/features/settings/runtime_view.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/support.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A worker whose state is whatever the test says.
class _Worker extends WorkerManager {
  _Worker() : super(null);

  WorkerState shown = WorkerState.stopped;
  WorkerInfo? shownInfo;
  AppError? shownError;
  int? shownPid;

  @override
  WorkerState get state => shown;
  @override
  WorkerInfo? get info => shownInfo;
  @override
  AppError? get error => shownError;
  @override
  int? get processId => shownPid;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('settings, state by state', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=...');
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    final boundary = GlobalKey();
    final worker = _Worker();
    final themes = ThemeController(_dark ? ThemeMode.dark : ThemeMode.light);
    final tick = ValueNotifier<int>(0);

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
            home: Scaffold(
              body: ListenableBuilder(
                listenable: Listenable.merge([themes, tick]),
                builder: (context, _) =>
                    RuntimeView(worker: worker, themeController: themes),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 600));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> setState(void Function() change) async {
      change();
      // The view reads the worker when it builds; build it again.
      tick.value++;
      await tester.pump(const Duration(milliseconds: 200));
    }

    await shot('1-stopped');

    await setState(() {
      worker
        ..shown = WorkerState.ready
        ..shownPid = 48213
        ..shownInfo = const WorkerInfo(
          workerVersion: '0.2.0',
          pythonVersion: '3.12.13',
          pythonExecutable:
              '/Users/me/Documents/Workspace/ml-360/runtime/.venv/bin/python',
          supportedFormats: [
            'gguf',
            'numpy',
            'onnx',
            'pytorch',
            'safetensors',
            'tflite',
          ],
          supportedOperations: [
            'diagnostics.self_test',
            'inference.run',
            'inference.image',
            'inference.text',
            'inference.camera',
            'inference.llm',
          ],
          frameworks: ['onnx 1.23.2', 'safetensors 0.7.0', 'torch 2.9.1'],
        );
    });
    await shot('2-ready');

    await setState(() {
      worker
        ..shown = WorkerState.failed
        ..shownInfo = null
        ..shownPid = null
        ..shownError = AppError(
          ErrorCode.dependencyMissing,
          'No Python worker environment was found.',
          component: 'worker',
          details: 'runtime is not set up: no interpreter at /Users/me/ml-360/runtime/.venv/bin/python (run runtime/dev.py setup)',
        );
    });
    await shot('3-failed');

    await setState(() {
      worker
        ..shown = WorkerState.starting
        ..shownError = null;
    });
    await shot('4-starting');
  });
}
