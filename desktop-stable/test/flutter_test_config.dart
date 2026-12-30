import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/persistence/project_app_files.dart';
import 'package:ml_studio_desktop/features/models/model_formats.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

FormatDescription _format(
  String id,
  String name,
  List<String> extensions, {
  bool canRun = false,
  String kind = 'weights_only',
}) => FormatDescription(
  id: id,
  displayName: name,
  extensions: extensions,
  artifactKind: kind,
  canRun: canRun,
);

/// Widget tests have no runtime, so they start with the formats one describes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  updateFormatCatalog([
    _format('onnx', 'ONNX', ['.onnx'], canRun: true, kind: 'complete'),
    _format('safetensors', 'SafeTensors', ['.safetensors']),
    _format('pytorch', 'PyTorch checkpoint', ['.pt', '.pth', '.bin']),
    _format(
      'tflite',
      'TensorFlow Lite',
      ['.tflite'],
      canRun: true,
      kind: 'complete',
    ),
    _format('gguf', 'GGUF', ['.gguf']),
    _format('numpy', 'NumPy', ['.npy', '.npz']),
  ]);
  // Each test starts with an empty app folder, as a first launch would: the app remembers how a project was left
  // there, and one test must not find what the one before it saved.
  late Directory app;
  setUp(() {
    app = Directory.systemTemp.createTempSync('mlsapp');
    ProjectAppFiles.configure(app);
  });
  tearDown(() {
    try {
      app.deleteSync(recursive: true);
    } on FileSystemException {
      // A test that left a file open; the temp folder is swept by the system.
    }
  });
  await testMain();
}
