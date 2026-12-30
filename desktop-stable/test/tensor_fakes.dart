import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ml_studio_desktop/features/models/model_backend.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_data_source.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

AppError workerError(ErrorCode code, String message) =>
    AppError(code, message, component: 'adapter', recoverable: true);

/// Tensor values held in memory: element `i` of a tensor is `i / 4`.
class FakeTensorSource implements TensorDataSource {
  final requests = <(String, List<int>, List<int>)>[];
  final statsRequests = <String>[];
  int cancelled = 0;
  AppError? sliceError;
  AppError? statsError;

  /// When set, reads and statistics wait for the test to complete them.
  bool holdSlices = false;
  bool holdStats = false;
  final slices = <Completer<void>>[];
  final stats_ = <Completer<void>>[];
  bool exactStats = true;

  @override
  Future<TensorSlice> readSlice(
    String tensorName, {
    List<int> starts = const [],
    List<int> lengths = const [],
  }) async {
    requests.add((tensorName, starts, lengths));
    if (holdSlices) {
      final gate = Completer<void>();
      slices.add(gate);
      await gate.future;
    }
    if (sliceError case final error?) throw error;
    final count = lengths.fold<int>(1, (a, b) => a * b);
    final first = starts.isEmpty ? 0 : starts.last;
    return TensorSlice(
      dtype: 'float32',
      shape: lengths,
      values: [for (var i = 0; i < count; i++) (first + i) / 4],
      exact: true,
    );
  }

  @override
  Future<TensorStatsResult> stats(
    String tensorName, {
    Future<void>? cancelWhen,
  }) async {
    statsRequests.add(tensorName);
    if (holdStats) {
      final gate = Completer<void>();
      stats_.add(gate);
      var stopped = false;
      await Future.any([
        gate.future,
        if (cancelWhen != null) cancelWhen.then((_) => stopped = true),
      ]);
      if (stopped) {
        cancelled++;
        throw workerError(ErrorCode.taskCancelled, 'cancelled');
      }
    }
    if (statsError case final error?) throw error;
    return TensorStatsResult(
      min: -1.5,
      max: 2.5,
      mean: 0.125,
      std: 0.75,
      nanCount: 0,
      infCount: 0,
      zeroCount: 3,
      elementCount: 4096,
      sampledElements: exactStats ? 4096 : 1024,
      exact: exactStats,
    );
  }
}

class FakeModelBackend implements ModelBackend {
  FakeModelBackend({Uint8List? graph}) : graph = graph ?? weightsBytes(llm());

  @override
  bool ready = true;
  @override
  List<String>? supportedFormats = [
    'onnx',
    'safetensors',
    'pytorch',
    'tflite',
    'gguf',
    'numpy',
  ];
  @override
  List<String>? supportedOperations = ['inference.run'];

  Uint8List graph;
  ArtifactInspection? inspection;
  AppError? inspectError;
  final inspected = <String>[];
  final source = FakeTensorSource();

  @override
  Future<ArtifactInspection> inspect(String path) async {
    inspected.add(path);
    if (inspectError case final error?) throw error;
    return inspection!;
  }

  @override
  Future<Uint8List> getGraph(String path) async => graph;

  @override
  TensorDataSource tensors(String path) => source;

  /// Consented conversions, and what each one gives back.
  final converted = <(String, String)>[];
  List<int>? convertedShape;
  Future<String> Function()? onConvert;

  /// Files loaded in the sandbox, and what each one gives back.
  final loaded = <(String, String)>[];
  Future<String> Function()? onLoad;

  @override
  Future<String> loadPickled(
    String source,
    String outputDir, {
    required String project,
    Future<void>? cancelWhen,
  }) async {
    loaded.add((source, outputDir));
    return onLoad!();
  }

  /// Weights made runnable: what was asked, and what each one gives back.
  final weightsMade = <Map<String, Object?>>[];
  Future<String> Function()? onWeights;

  @override
  Future<String> weightsToOnnx(
    String source,
    String outputDir, {
    required String project,
    String? architecture,
    List<String>? classNames,
    int imageSize = 224,
    Future<void>? cancelWhen,
  }) async {
    weightsMade.add({
      'source': source,
      'outputDir': outputDir,
      'architecture': architecture,
      'classNames': classNames,
      'imageSize': imageSize,
    });
    return onWeights!();
  }

  @override
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    required String project,
    List<int>? inputShape,
    Future<void>? cancelWhen,
  }) async {
    converted.add((source, outputDir));
    convertedShape = inputShape;
    return onConvert!();
  }
}

ArtifactInspection inspectionOf(
  String format,
  String kind, {
  List<String> warnings = const [],
  int nodes = 0,
}) => ArtifactInspection(
  format: format,
  artifactKind: kind,
  modelName: 'm',
  framework: null,
  frameworkVersion: null,
  supportLevel: warnings.isEmpty ? 'full' : 'partial',
  warnings: warnings,
  sizeBytes: 5 << 20,
  nodeCount: nodes,
);

Map<String, Object?> tensorRecord(
  String name,
  List<int> shape, {
  String dtype = 'float32',
  int width = 4,
}) => {
  'name': name,
  'shape': shape,
  'dtype': dtype,
  'source_dtype': dtype.toUpperCase(),
  'provenance': 'declared',
  'byte_size': shape.fold<int>(1, (a, b) => a * b) * width,
  'external': false,
};

/// The tensor names of a small language model: 3 + 9 per layer.
List<Map<String, Object?>> llm({int layers = 33}) => [
  tensorRecord('model.embed_tokens.weight', [32000, 512]),
  for (var i = 0; i < layers; i++) ...[
    for (final part in ['q_proj', 'k_proj', 'v_proj', 'o_proj'])
      tensorRecord(
        'model.layers.$i.self_attn.$part.weight',
        [512, 512],
        dtype: 'bfloat16',
        width: 2,
      ),
    for (final (part, shape) in [
      ('gate_proj', [2048, 512]),
      ('up_proj', [2048, 512]),
      ('down_proj', [512, 2048]),
    ])
      tensorRecord(
        'model.layers.$i.mlp.$part.weight',
        shape,
        dtype: 'bfloat16',
        width: 2,
      ),
    tensorRecord('model.layers.$i.input_layernorm.weight', [512]),
    tensorRecord('model.layers.$i.post_attention_layernorm.weight', [512]),
  ],
  tensorRecord('model.norm.weight', [512]),
  tensorRecord('lm_head.weight', [32000, 512]),
];

Map<String, Object?> weightsIrJson(
  List<Map<String, Object?>> tensors, {
  String format = 'safetensors',
  List<String> warnings = const [],
  Map<String, Object?>? details,
}) => {
  'schema_version': '1.1',
  'model': {
    'name': 'tiny-llm',
    'source_format': format,
    'support_level': warnings.isEmpty ? 'full' : 'partial',
    'warnings': warnings,
    'opsets': <String, Object?>{},
    'format_details': ?details,
    'graphs': [
      {
        'id': 'main',
        'name': '',
        'nodes': <Object>[],
        'edges': <Object>[],
        'inputs': <Object>[],
        'outputs': <Object>[],
        'initializers': tensors,
      },
    ],
  },
};

Uint8List weightsBytes(
  List<Map<String, Object?>> tensors, {
  String format = 'safetensors',
}) => Uint8List.fromList(
  utf8.encode(jsonEncode(weightsIrJson(tensors, format: format))),
);

ModelIr weightsIr(
  List<Map<String, Object?>> tensors, {
  String format = 'safetensors',
  List<String> warnings = const [],
  Map<String, Object?>? details,
}) => ModelIr.fromJson(
  weightsIrJson(tensors, format: format, warnings: warnings, details: details),
);
