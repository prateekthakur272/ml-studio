import 'dart:async';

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
  await testMain();
}
