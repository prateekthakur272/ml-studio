import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/settings/runtime_view.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

class _Worker extends WorkerManager {
  _Worker() : super(null);

  WorkerState shown = WorkerState.stopped;
  WorkerInfo? shownInfo;
  AppError? shownError;

  @override
  WorkerState get state => shown;
  @override
  WorkerInfo? get info => shownInfo;
  @override
  AppError? get error => shownError;
  @override
  int? get processId => shown == WorkerState.ready ? 4242 : null;
}

void main() {
  const info = WorkerInfo(
    workerVersion: '0.2.0',
    pythonVersion: '3.12.13',
    pythonExecutable: '/venv/bin/python',
    supportedFormats: ['onnx', 'gguf'],
    // No camera, and no chat.
    supportedOperations: ['inference.run', 'inference.image', 'inference.text'],
    frameworks: ['onnx 1.23'],
  );

  Future<(_Worker, FakeServices)> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final worker = _Worker();
    final fake = FakeServices();
    await tester.pumpWidget(
      withServices(
        fake,
        RuntimeView(
          worker: worker,
          themeController: ThemeController(ThemeMode.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (worker, fake);
  }

  /// The Runtime page, which a worker that is not failing does not open on.
  Future<void> openRuntime(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('settings-runtime')));
    await tester.pumpAndSettle();
  }

  testWidgets('a ready worker shows what it can do and what it lacks', (
    tester,
  ) async {
    final (worker, _) = await pump(tester);
    worker
      ..shown = WorkerState.ready
      ..shownInfo = info;
    // The page follows the worker; a new frame is enough here.
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        RuntimeView(
          worker: worker,
          themeController: ThemeController(ThemeMode.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openRuntime(tester);
    expect(find.text('Worker: ready'), findsOneWidget);
    expect(find.textContaining('process 4242'), findsOneWidget);
    expect(find.text('Run models'), findsOneWidget);
    expect(find.text('needs opencv'), findsOneWidget);
    expect(find.text('needs llama-cpp-python'), findsOneWidget);
    expect(find.text('3.12.13'), findsOneWidget);
    expect(find.text('Restart worker'), findsOneWidget);
  });

  testWidgets(
    'the card names the runtime for what it is: a Python or a native program',
    (tester) async {
      Future<void> show(WorkerInfo shown) async {
        final worker = _Worker()
          ..shown = WorkerState.ready
          ..shownInfo = shown;
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          withServices(
            FakeServices(),
            RuntimeView(
              worker: worker,
              themeController: ThemeController(ThemeMode.light),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRuntime(tester);
      }

      await show(info);
      expect(info.isNative, isFalse);
      expect(find.text('Runtime Python'), findsOneWidget);
      expect(find.text('Runtime interpreter'), findsOneWidget);
      expect(find.textContaining('ML Studio’s own Python'), findsOneWidget);

      const native = WorkerInfo(
        workerVersion: '0.2.0',
        pythonVersion: '3.12.13',
        pythonExecutable: '/App/Contents/Resources/service/mlstudio-service',
        supportedFormats: ['onnx'],
        supportedOperations: ['inference.run'],
        frameworks: ['onnx 1.23'],
      );
      await show(native);
      expect(native.isNative, isTrue);
      expect(find.text('Runtime Python'), findsNothing);
      expect(find.text('Built with Python'), findsOneWidget);
      expect(find.text('Runtime program'), findsOneWidget);
      expect(
        find.textContaining('a program that comes with the app'),
        findsOneWidget,
      );
      expect(find.textContaining('own Python'), findsNothing);
    },
  );

  testWidgets('a failure says what to do and its diagnostics can be copied', (
    tester,
  ) async {
    final fake = FakeServices();
    final worker = _Worker()
      ..shown = WorkerState.failed
      ..shownError = AppError(
        ErrorCode.dependencyMissing,
        'No Python worker environment was found.',
        component: 'worker',
        details: 'no interpreter at /x/python',
      );
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      withServices(
        fake,
        RuntimeView(
          worker: worker,
          themeController: ThemeController(ThemeMode.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No Python worker environment was found.'),
      findsOneWidget,
    );
    expect(find.textContaining('scripts/dev.py setup'), findsOneWidget);
    expect(find.text('no interpreter at /x/python'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('copy-diagnostics')));
    await tester.pump();
    final copied = fake.copied.single;
    expect(copied, contains('Worker: failed'));
    expect(copied, contains('DEPENDENCY_MISSING'));
    expect(copied, contains('no interpreter at /x/python'));
  });

  testWidgets('each section is a page of its own', (tester) async {
    await pump(tester);
    // It opens on Appearance, and only that card is there.
    expect(find.text('Appearance'), findsWidgets);
    expect(find.text('Release notes'), findsNothing);
    expect(find.text('Worker: stopped'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-about')));
    await tester.pumpAndSettle();
    expect(find.text('Release notes'), findsOneWidget);
    expect(find.text('System'), findsNothing, reason: 'the Appearance card');
    await openRuntime(tester);
    expect(find.text('Release notes'), findsNothing);
    expect(find.textContaining('Worker:'), findsWidgets);
  });

  testWidgets('a failed worker opens Settings on the Runtime page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final worker = _Worker()..shown = WorkerState.failed;
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        RuntimeView(
          worker: worker,
          themeController: ThemeController(ThemeMode.light),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Worker: failed'), findsOneWidget);
  });
}
