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
  String path = '';
  bool cancelled = false;
}

/// One call made to [FakePlaygroundBackend.benchmark]; the test sends events.
class FakeBenchmark {
  FakeBenchmark(
    this.mode,
    this.options,
    this.image,
    this.provider,
    this.warmup,
    this.iterations,
    this.maxSeconds,
  );

  final String mode;
  final Map<String, Object?> options;
  final Uint8List? image;
  final String provider;
  final int warmup;
  final int iterations;
  final double maxSeconds;
  bool cancelled = false;
  late final controller = StreamController<BenchmarkEvent>(
    onCancel: () => cancelled = true,
  );
}

/// A finished benchmark, as the runtime would summarise it.
BenchmarkSummary sampleBenchmark({
  int iterations = 4,
  double p50 = 10,
  bool inference = true,
  bool stoppedEarly = false,
}) => BenchmarkSummary.fromJson({
  'cold_ms': 120.0,
  'warmup': 2,
  'requested_iterations': iterations,
  'iterations': iterations,
  'stopped_early': stoppedEarly,
  'elapsed_s': iterations * p50 / 1000,
  'throughput_per_s': 1000 / p50,
  'latency_ms': {
    'mean': p50,
    'std': 1.0,
    'min': p50 - 1,
    'max': p50 + 3,
    'p50': p50,
    'p90': p50 + 2,
    'p95': p50 + 2.5,
    'p99': p50 + 3,
  },
  'histogram': {
    'low': p50 - 1,
    'high': p50 + 3,
    'counts': [1, 2, 0, 1],
  },
  'samples_ms': [for (var i = 0; i < iterations; i++) p50 - 1 + i],
  if (inference)
    'inference_ms': {
      'mean': p50 / 2,
      'std': 0.5,
      'min': p50 / 2 - 1,
      'max': p50 / 2 + 1,
      'p50': p50 / 2,
      'p90': p50 / 2 + 0.5,
      'p95': p50 / 2 + 0.7,
      'p99': p50 / 2 + 1,
    },
});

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

  /// Answers for particular model paths, when a test needs two models.
  final resultsByPath = <String, InferenceResult>{};
  final signaturesByPath = <String, ModelSignature>{};
  final describedPaths = <String>[];

  /// Runs of these paths fail with the given error.
  final errorsByPath = <String, AppError>{};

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
    describedPaths.add(path);
    final error = describeError;
    if (error != null) throw error;
    return signaturesByPath[path] ?? signature;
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
    final run = FakeRun(mode, options, image, provider, Completer())
      ..path = path;
    runs.add(run);
    cancelWhen?.then((_) => run.cancelled = true);
    final error = errorsByPath[path] ?? runError;
    if (error != null) {
      if (errorsByPath[path] == null) runError = null;
      return Future.error(error);
    }
    if (!holdRuns) run.completer.complete(resultsByPath[path] ?? result);
    return run.completer.future;
  }

  /// Each call of [benchmark], with the controller that feeds it.
  final benchmarks = <FakeBenchmark>[];

  @override
  Stream<BenchmarkEvent> benchmark(
    String path,
    String mode,
    Map<String, Object?> options, {
    Uint8List? image,
    String provider = '',
    int warmup = 0,
    int iterations = 0,
    double maxSeconds = 0,
  }) {
    final call = FakeBenchmark(
      mode,
      options,
      image,
      provider,
      warmup,
      iterations,
      maxSeconds,
    );
    benchmarks.add(call);
    return call.controller.stream;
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
  String inputName = 'input',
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
      'name': inputName,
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

/// A result that carries whole outputs, as a run with `raw_outputs` would.
InferenceResult resultWithRaw(
  Map<String, List<double>> outputs, {
  String provider = 'CPUExecutionProvider',
  double inferenceMs = 5,
}) => InferenceResult(
  provider: provider,
  timings: Timings(
    preprocess: 1,
    inference: inferenceMs,
    postprocess: 1,
    total: inferenceMs + 2,
  ),
  inputs: const [],
  outputs: const [],
  predictions: sampleResult().predictions,
  tokens: null,
  notes: const [],
  rawOutputs: [
    for (final e in outputs.entries)
      RawOutput(
        name: e.key,
        dtype: 'float32',
        shape: [1, e.value.length],
        values: Float32List.fromList(e.value),
      ),
  ],
);
