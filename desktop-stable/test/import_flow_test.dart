import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/model_list.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'support.dart';
import 'tensor_fakes.dart';

void main() {
  late FakeModelBackend backend;
  late MemoryArtifacts artifacts;
  late ModelsController models;
  String? picked;
  late Directory sources;

  /// A real file to import (the import copies it into the project).
  String src(String name) {
    final file = File(p.join(sources.path, name))..writeAsBytesSync([1, 2, 3]);
    return file.path;
  }

  final project = Project(
    id: 'p0',
    name: 'Demo',
    rootPath: p.join(Directory.systemTemp.path, 'mls-import-test'),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    schemaVersion: 1,
  );

  Future<void> pumpList(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        SingleChildScrollView(
          child: ListenableBuilder(
            listenable: models,
            builder: (context, _) => ModelList(
              project: project,
              models: models,
              pickModelFile: () async => picked,
              onOpen: (_) {},
              onRemoved: (_) {},
              onPlayground: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The tensor count is parsed on another isolate, which needs real time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// Waits for the import to end: the file is really copied, and each step of that needs real time and then a frame.
  Future<void> importDone(WidgetTester tester) async {
    for (var i = 0; i < 100 && models.importing.isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> startImport(WidgetTester tester) async {
    await tester.tap(find.text('Import model'));
    await settle(tester);
  }

  setUp(() {
    sources = Directory.systemTemp.createTempSync('mls-import-src');
    Directory(project.rootPath).createSync(recursive: true);
    addTearDown(() {
      sources.deleteSync(recursive: true);
      Directory(project.rootPath).deleteSync(recursive: true);
    });
    backend = FakeModelBackend(graph: weightsBytes(llm(layers: 2)));
    artifacts = MemoryArtifacts();
    models = ModelsController(
      artifacts,
      WorkerManager(null),
      quietLog(),
      backend: backend,
    );
    picked = src('llm.safetensors');
  });

  testWidgets('shows what was detected before anything is registered', (
    tester,
  ) async {
    backend.inspection = inspectionOf(
      'safetensors',
      'weights_only',
      warnings: ['Metadata was cut short.'],
    );
    await pumpList(tester);
    await startImport(tester);
    expect(find.byKey(const ValueKey('import-detected')), findsOneWidget);
    expect(find.text('SafeTensors'), findsOneWidget);
    expect(find.text('weights only'), findsOneWidget);
    expect(find.text('21 tensors'), findsOneWidget);
    expect(find.text('5.0 MiB'), findsOneWidget);
    expect(find.text('partial support'), findsOneWidget);
    expect(find.text('Metadata was cut short.'), findsOneWidget);
    expect(artifacts.items, isEmpty);

    await tester.tap(find.text('Copy into project'));
    // The file is really copied, which needs real time.
    await importDone(tester);
    final (artifact, record) = artifacts.items.single;
    expect(
      (artifact.format, artifact.artifactKind),
      ('safetensors', 'weights_only'),
    );
    expect(record.supportLevel, 'partial');
    // Inspected once: the confirmed result is what is stored.
    expect(backend.inspected, hasLength(1));
    // The card says what it is and why it cannot run.
    expect(find.text('weights only'), findsOneWidget);
    expect(find.textContaining('nodes'), findsNothing);
    expect(
      find.byTooltip(
        'SafeTensors files cannot be run here yet; open the Tensors view to '
        'inspect the weights',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a graph model shows its node count and can run', (tester) async {
    picked = src('m.tflite');
    backend.inspection = inspectionOf('tflite', 'complete', nodes: 12);
    await pumpList(tester);
    await startImport(tester);
    expect(find.text('12 nodes'), findsOneWidget);
    expect(find.text('TensorFlow Lite'), findsOneWidget);
    await tester.tap(find.text('Copy into project'));
    await importDone(tester);
    expect(find.byTooltip('Try the model on your own input'), findsOneWidget);
  });

  testWidgets('cancel registers nothing', (tester) async {
    backend.inspection = inspectionOf('safetensors', 'weights_only');
    await pumpList(tester);
    await startImport(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(artifacts.items, isEmpty);
  });

  for (final (code, message, title) in [
    (
      ErrorCode.unsafeFormatRequiresConsent,
      "This file asks Python to run code ('os.system'). It was not loaded.",
      'Not loaded: this file asks to run code',
    ),
    (
      ErrorCode.unsupportedFormat,
      'This is a legacy PyTorch file, which cannot be read.',
      'This format is not supported',
    ),
  ]) {
    testWidgets('a refusal (${code.wireName}) is explained', (tester) async {
      picked = src('bad.pt');
      backend.inspectError = workerError(code, message);
      await pumpList(tester);
      await startImport(tester);
      expect(find.text('Cannot import bad.pt'), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(
        find.textContaining('does not run code from model files'),
        findsOneWidget,
      );
      expect(find.textContaining(code.wireName), findsOneWidget);
      expect(find.text('Copy into project'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(artifacts.items, isEmpty);
    });
  }

  testWidgets('an ONNX-only worker refuses clearly', (tester) async {
    backend
      ..supportedFormats = ['onnx']
      ..inspectError = workerError(
        ErrorCode.unsupportedFormat,
        'The worker cannot read this format.',
      );
    await pumpList(tester);
    await startImport(tester);
    expect(
      find.textContaining('cannot read SafeTensors files. It reads: ONNX.'),
      findsOneWidget,
    );
  });

  testWidgets('a pickle is asked about, and offered the sandbox', (
    tester,
  ) async {
    picked = src('clf.pkl');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      'Pickle files run code when they are loaded, so they are not opened '
      'directly. They can be loaded inside a sandbox.',
      component: 'adapter',
    );
    await pumpList(tester);
    await startImport(tester);
    expect(find.text('Cannot import clf.pkl'), findsOneWidget);
    expect(find.byKey(const ValueKey('import-sandbox-load')), findsOneWidget);
    // Not a whole model, so ONNX is not on offer.
    expect(find.text('Convert to ONNX…'), findsNothing);
  });

  testWidgets('a file is loaded in the sandbox only after consent', (
    tester,
  ) async {
    picked = src('rf-detr-medium.pth');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      "This file asks Python to run code ('argparse.Namespace'). It was not "
      'loaded.',
      component: 'adapter',
    );
    backend.onLoad = () async {
      backend.inspectError = null;
      backend.inspection = inspectionOf('safetensors', 'weights_only');
      return p.join(
        project.rootPath,
        'artifacts',
        'models',
        'rf-detr-medium.safetensors',
      );
    };
    await pumpList(tester);
    await startImport(tester);
    expect(find.textContaining('load it in a sandbox'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('import-sandbox-load')));
    await settle(tester);
    expect(
      find.textContaining('Loading runs the code inside this file'),
      findsOneWidget,
    );
    expect(find.textContaining('SafeTensors file'), findsOneWidget);
    expect(find.byKey(const ValueKey('convert-shape')), findsNothing);
    expect(backend.loaded, isEmpty); // nothing runs before the confirmation

    await tester.tap(find.text('I trust this file, load it'));
    await settle(tester);
    expect(backend.loaded.single.$1, picked);
    expect(
      backend.loaded.single.$2,
      p.join(project.rootPath, 'artifacts', 'models'),
    );
    expect(backend.converted, isEmpty);
    await tester.tap(find.text('Add to project'));
    await settle(tester);
    final added = await artifacts.list(project.id);
    expect(added.single.$1.displayName, 'rf-detr-medium.safetensors');
  });

  testWidgets('a failed sandbox load says why and can be left', (tester) async {
    picked = src('needs-library.pth');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      "This file asks Python to run code ('rfdetr.Config').",
      component: 'adapter',
    );
    backend.onLoad = () async => throw AppError(
      ErrorCode.internalError,
      "The file could not be loaded: This file needs the Python package 'rfdetr', which is not in the sandbox.",
      component: 'models',
    );
    await pumpList(tester);
    await startImport(tester);
    await tester.tap(find.byKey(const ValueKey('import-sandbox-load')));
    await settle(tester);
    await tester.tap(find.text('I trust this file, load it'));
    await settle(tester);
    expect(find.textContaining("package 'rfdetr'"), findsOneWidget);
    expect(
      find.text('I trust this file, load it'),
      findsOneWidget,
    ); // can retry
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(artifacts.items, isEmpty);
  });

  testWidgets('importing is disabled without a worker', (tester) async {
    backend.ready = false;
    await pumpList(tester);
    expect(
      find.textContaining('Importing needs the Python worker'),
      findsOneWidget,
    );
    // Not a dead end: the way forward is a button.
    expect(find.byKey(const ValueKey('start-worker')), findsOneWidget);
    expect(models.canImport, isFalse);
  });

  testWidgets('a model is converted only after consent', (tester) async {
    picked = src('yolov8n.pt');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      "This is a full pickled model; it refers to 'ultralytics.nn.tasks.DetectionModel'.",
      component: 'adapter',
    );
    backend.onConvert = () async {
      backend.inspectError = null;
      backend.inspection = inspectionOf('onnx', 'complete', nodes: 3);
      return p.join(project.rootPath, 'artifacts', 'models', 'yolov8n.onnx');
    };
    await pumpList(tester);
    await startImport(tester);

    await tester.tap(find.text('Convert to ONNX…'));
    await settle(tester);
    expect(
      find.textContaining('runs the code inside this file'),
      findsOneWidget,
    );
    expect(backend.converted, isEmpty);

    await tester.tap(find.text('I trust this file, convert'));
    await settle(tester);
    expect(backend.converted.single.$1, picked);
    await tester.tap(find.text('Add to project'));
    await settle(tester);

    final added = await artifacts.list(project.id);
    expect(added.single.$1.displayName, 'yolov8n.onnx');
  });

  testWidgets('other unsafe files are not offered ONNX conversion', (
    tester,
  ) async {
    picked = src('other.pt');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      "This file asks Python to run code ('os.system').",
      component: 'adapter',
    );
    await pumpList(tester);
    await startImport(tester);
    expect(find.textContaining('Convert to ONNX'), findsNothing);
  });

  testWidgets('an input shape is passed on when given', (tester) async {
    picked = src('net.pt');
    backend.inspectError = AppError(
      ErrorCode.unsafeFormatRequiresConsent,
      "This is a full pickled model; it refers to 'torch.nn.Linear'.",
      component: 'adapter',
    );
    backend.onConvert = () async {
      backend.inspectError = null;
      backend.inspection = inspectionOf('onnx', 'complete', nodes: 1);
      return p.join(project.rootPath, 'artifacts', 'models', 'net.onnx');
    };
    await pumpList(tester);
    await startImport(tester);
    await tester.tap(find.text('Convert to ONNX…'));
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('convert-shape')), '1, 4');
    await tester.tap(find.text('I trust this file, convert'));
    await settle(tester);
    expect(backend.convertedShape, [1, 4]);
  });
}
