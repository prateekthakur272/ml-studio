import 'dart:async';
import 'dart:typed_data';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'package:ml_studio_desktop/features/playground/playground_backend.dart';

/// One call made to [FakePlaygroundBackend.run].
class FakeRun {
  FakeRun(this.mode, this.options, this.image, this.provider, this.completer);

  final String mode;
  final Map<String, Object?> options;
  final Uint8List? image;
  final String provider;
  final Completer<InferenceResult> completer;
  bool cancelled = false;
}

/// An in-memory backend for tests and previews. Runs finish immediately with
/// [result] unless [holdRuns] is set, in which case the test completes them.
class FakePlaygroundBackend implements PlaygroundBackend {
  FakePlaygroundBackend({
    required this.signature,
    InferenceResult? result,
    this.cameras = const CameraList(
      cameras: [CameraDevice(index: 0, name: 'FaceTime HD Camera')],
      problem: '',
    ),
  }) : result = result ?? sampleResult();

  ModelSignature signature;
  InferenceResult result;
  CameraList cameras;

  /// Thrown by the next call of each kind, then cleared.
  AppError? describeError;
  AppError? runError;
  AppError? cameraListError;
  bool holdRuns = false;

  final runs = <FakeRun>[];
  int describeCalls = 0;
  int cameraListCalls = 0;

  /// Frames sent here reach the current camera stream.
  StreamController<CameraFrameResult>? cameraController;
  final cameraStarts = <Map<String, Object?>>[];
  int cameraCancels = 0;

  @override
  Future<ModelSignature> describe(String path) async {
    describeCalls++;
    final error = describeError;
    if (error != null) throw error;
    return signature;
  }

  @override
  Future<InferenceResult> run(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    Future<void>? cancelWhen,
  }) {
    final run = FakeRun(mode, options, image, provider, Completer());
    runs.add(run);
    cancelWhen?.then((_) => run.cancelled = true);
    final error = runError;
    if (error != null) {
      runError = null;
      return Future.error(error);
    }
    if (!holdRuns) run.completer.complete(result);
    return run.completer.future;
  }

  @override
  Future<CameraList> listCameras() async {
    cameraListCalls++;
    final error = cameraListError;
    if (error != null) throw error;
    return cameras;
  }

  @override
  Stream<CameraFrameResult> streamCamera(
    String path,
    int cameraIndex,
    Map<String, Object?> options, {
    String provider = '',
    double maxFps = 0,
  }) {
    cameraStarts.add({
      'camera_index': cameraIndex,
      'options': options,
      'provider': provider,
      'max_fps': maxFps,
    });
    final controller = cameraController = StreamController<CameraFrameResult>(
      onCancel: () => cameraCancels++,
    );
    return controller.stream;
  }
}

/// A 1x1 transparent PNG, for previews that must decode.
final Uint8List kTinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

ModelSignature sampleSignature({
  String suggested = 'image',
  bool image = true,
  bool text = true,
  bool camera = true,
  bool tensors = true,
  bool dynamicSize = false,
  bool detector = false,
  List<String> warnings = const [],
}) => ModelSignature.fromJson({
  'detector': detector,
  'schema_version': '1.0',
  'model': {
    'name': 'resnet',
    'path': '/models/resnet.onnx',
    'size_bytes': 102400,
  },
  'inputs': [
    {
      'name': 'input',
      'dtype': 'float32',
      'shape': ['batch', 3, 224, 224],
      'role_hint': 'image',
    },
  ],
  'outputs': [
    {
      'name': 'logits',
      'dtype': 'float32',
      'shape': ['batch', 1000],
    },
  ],
  'providers': ['CPUExecutionProvider', 'CoreMLExecutionProvider'],
  'suggested_mode': suggested,
  'image': {
    'input': 'input',
    'layout': 'NCHW',
    'channels': 3,
    'height': dynamicSize ? null : 224,
    'width': dynamicSize ? null : 224,
    'dtype': 'float32',
  },
  'text': {
    'input_ids': 'input_ids',
    'attention_mask': 'attention_mask',
    'token_type_ids': null,
    'max_length': 128,
    'tokenizer_path': '/models/tokenizer.json',
    'labels': ['NEG', 'POS'],
  },
  'labels': {'path': '/models/labels.txt', 'count': 1000},
  'capabilities': {
    'image': image,
    'text': text,
    'camera': camera,
    'tensors': tensors,
  },
  'warnings': warnings,
});

/// A five-class classification with an output tensor and tokens.
InferenceResult sampleResult({bool tokens = false}) =>
    InferenceResult.fromJson({
      'schema_version': '1.0',
      'provider': 'CPUExecutionProvider',
      'timings_ms': {
        'preprocess': 1.2,
        'inference': 5.3,
        'postprocess': 0.4,
        'total': 7.0,
      },
      'inputs': [
        {
          'name': 'input',
          'dtype': 'float32',
          'shape': [1, 3, 224, 224],
        },
      ],
      'outputs': [
        {
          'name': 'logits',
          'dtype': 'float32',
          'shape': [1, 1000],
          'stats': {
            'min': -3.1,
            'max': 9.2,
            'mean': 0.0,
            'std': 1.4,
            'nan_count': 0,
            'inf_count': 0,
            'exact': true,
          },
          'first_values': [0.1, -0.2, 0.35, 'nan', 1.5, -2.25, 'inf', 0.0],
          'values_truncated': true,
        },
      ],
      'predictions': [
        {
          'output': 'logits',
          'kind': 'classification',
          'softmax_applied': true,
          'top_k': [
            {'index': 281, 'label': 'tabby cat', 'score': 0.82},
            {'index': 282, 'label': 'tiger cat', 'score': 0.11},
            {'index': 285, 'label': 'Egyptian cat', 'score': 0.04},
            {'index': 283, 'label': 'Persian cat', 'score': 0.02},
            {'index': 287, 'label': 'lynx', 'score': 0.01},
          ],
        },
      ],
      if (tokens)
        'tokens': {
          'ids': [101, 2023, 3185, 2001, 2307, 102],
          'tokens': ['[CLS]', 'this', 'movie', 'was', 'great', '[SEP]'],
          'truncated': false,
        },
      'notes': ['scores were softmaxed because the output did not sum to 1'],
    });

/// A camera frame for the fake stream.
CameraFrameResult sampleFrame(int timestampMs, {double total = 20}) =>
    CameraFrameResult(
      jpeg: kTinyPng,
      provider: 'CPUExecutionProvider',
      timings: Timings(total: total),
      predictions: sampleResult().predictions,
      timestampMs: timestampMs,
    );

/// Convenience for tests that need an [AppError] from the worker.
AppError fakeError(ErrorCode code, String message) =>
    AppError(code, message, component: 'adapter', recoverable: true);
