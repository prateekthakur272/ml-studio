import 'dart:convert';
import 'dart:typed_data';

/// Typed views of the playground JSON documents.
///
/// Parsing is defensive: a missing or oddly typed field becomes a default and
/// never throws, because the worker is a separate program that may be newer or
/// older than this app. Only a document that is not a JSON object at all is
/// rejected (with [FormatException]).

Map<String, Object?> decodeJsonObject(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const FormatException('not valid JSON');
  }
  if (decoded is! Map) throw const FormatException('not a JSON object');
  return decoded.cast<String, Object?>();
}

String? _string(Object? v) => v is String ? v : null;

String _stringOr(Object? v, String fallback) => v is String ? v : fallback;

bool _bool(Object? v, {bool fallback = false}) => v is bool ? v : fallback;

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num && v.isFinite && v == v.truncateToDouble()) return v.toInt();
  return null;
}

/// A JSON number, or one of the strings "nan", "inf", "-inf".
double? _double(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) {
    return switch (v.toLowerCase()) {
      'nan' => double.nan,
      'inf' || '+inf' || 'infinity' => double.infinity,
      '-inf' || '-infinity' => double.negativeInfinity,
      _ => null,
    };
  }
  return null;
}

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

List<Object?> _list(Object? v) => v is List ? v : const [];

List<String> _strings(Object? v) => [
  for (final item in _list(v))
    if (item is String) item,
];

/// One dimension of a tensor shape: an `int` (fixed), a `String` (symbolic)
/// or null (unknown).
typedef Dim = Object?;

List<Dim> _shape(Object? v) => [
  for (final d in _list(v))
    if (d is String) d else _int(d),
];

/// An input or output declared by the model.
class TensorSpec {
  const TensorSpec({
    required this.name,
    required this.dtype,
    required this.shape,
    this.roleHint = 'other',
  });

  factory TensorSpec.fromJson(Object? json) {
    final m = _map(json);
    return TensorSpec(
      name: _stringOr(m['name'], ''),
      dtype: _stringOr(m['dtype'], 'unknown'),
      shape: _shape(m['shape']),
      roleHint: _stringOr(m['role_hint'], 'other'),
    );
  }

  final String name;
  final String dtype;
  final List<Dim> shape;

  /// `image`, `text_ids`, `attention_mask`, `token_type_ids` or `other`.
  final String roleHint;

  /// True when every dimension is a fixed integer.
  bool get isStatic => shape.every((d) => d is int);
}

class ImageSpec {
  const ImageSpec({
    required this.input,
    required this.layout,
    required this.channels,
    required this.height,
    required this.width,
    required this.dtype,
  });

  static ImageSpec? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    return ImageSpec(
      input: _stringOr(m['input'], ''),
      layout: _stringOr(m['layout'], 'NCHW'),
      channels: _int(m['channels']) ?? 3,
      height: _int(m['height']),
      width: _int(m['width']),
      dtype: _stringOr(m['dtype'], 'float32'),
    );
  }

  final String input;
  final String layout;
  final int channels;

  /// Null when the model has a dynamic size: the user must supply it.
  final int? height;
  final int? width;
  final String dtype;

  bool get dynamicSize => height == null || width == null;
}

class TextSpec {
  const TextSpec({
    required this.inputIds,
    this.attentionMask,
    this.tokenTypeIds,
    this.maxLength,
    this.tokenizerPath,
    this.labels,
  });

  static TextSpec? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    final labels = m['labels'];
    return TextSpec(
      inputIds: _stringOr(m['input_ids'], ''),
      attentionMask: _string(m['attention_mask']),
      tokenTypeIds: _string(m['token_type_ids']),
      maxLength: _int(m['max_length']),
      tokenizerPath: _string(m['tokenizer_path']),
      labels: labels is List ? _strings(labels) : null,
    );
  }

  final String inputIds;
  final String? attentionMask;
  final String? tokenTypeIds;
  final int? maxLength;
  final String? tokenizerPath;

  /// From `id2label` in a config.json next to the model.
  final List<String>? labels;
}

class LabelsInfo {
  const LabelsInfo({required this.path, required this.count});

  static LabelsInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    final path = _string(m['path']);
    if (path == null) return null;
    return LabelsInfo(path: path, count: _int(m['count']) ?? 0);
  }

  final String path;
  final int count;
}

class PlaygroundCapabilities {
  const PlaygroundCapabilities({
    this.chat = false,
    this.image = false,
    this.text = false,
    this.camera = false,
    this.tensors = false,
  });

  factory PlaygroundCapabilities.fromJson(Object? json) {
    final m = _map(json);
    return PlaygroundCapabilities(
      image: _bool(m['image']),
      text: _bool(m['text']),
      camera: _bool(m['camera']),
      tensors: _bool(m['tensors']),
      chat: _bool(m['chat']),
    );
  }

  final bool chat;
  final bool image;
  final bool text;
  final bool camera;
  final bool tensors;
}

/// What a language model's header says about it.
class LlmHeader {
  const LlmHeader({
    required this.architecture,
    required this.hasChatTemplate,
    this.contextLength,
    this.layers,
    this.embeddingSize,
  });

  static LlmHeader? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    return LlmHeader(
      architecture: _stringOr(m['architecture'], 'unknown'),
      hasChatTemplate: _bool(m['has_chat_template']),
      contextLength: _int(m['context_length']),
      layers: _int(m['layers']),
      embeddingSize: _int(m['embedding_size']),
    );
  }

  final String architecture;

  /// Whether the file says how to format a conversation for this model.
  final bool hasChatTemplate;

  /// The longest text it was trained on, in tokens.
  final int? contextLength;
  final int? layers;
  final int? embeddingSize;
}

/// The model's signature as described by `DescribeModel`.
class ModelSignature {
  const ModelSignature({
    this.llm,
    this.detector = false,
    this.normalises = false,
    this.fixedInput = false,
    this.classNames = const [],
    required this.modelName,
    required this.modelPath,
    required this.sizeBytes,
    required this.inputs,
    required this.outputs,
    required this.providers,
    required this.suggestedMode,
    required this.image,
    required this.text,
    required this.labels,
    required this.capabilities,
    required this.warnings,
    this.schemaVersion = '',
  });

  factory ModelSignature.fromJson(Map<String, Object?> json) {
    final model = _map(json['model']);
    return ModelSignature(
      schemaVersion: _stringOr(json['schema_version'], ''),
      modelName: _stringOr(model['name'], ''),
      modelPath: _stringOr(model['path'], ''),
      sizeBytes: _int(model['size_bytes']) ?? 0,
      inputs: [for (final i in _list(json['inputs'])) TensorSpec.fromJson(i)],
      outputs: [for (final o in _list(json['outputs'])) TensorSpec.fromJson(o)],
      providers: _strings(json['providers']),
      suggestedMode: _stringOr(json['suggested_mode'], 'tensors'),
      image: ImageSpec.fromJson(json['image']),
      text: TextSpec.fromJson(json['text']),
      labels: LabelsInfo.fromJson(json['labels']),
      classNames: _strings(json['class_names']),
      llm: LlmHeader.fromJson(json['llm']),
      detector: _bool(json['detector']),
      normalises: _bool(json['normalises']),
      fixedInput: _bool(json['fixed_input']),
      capabilities: PlaygroundCapabilities.fromJson(json['capabilities']),
      warnings: _strings(json['warnings']),
    );
  }

  /// What the model calls its classes, when anything says.
  final List<String> classNames;

  /// Set for a language model.
  final LlmHeader? llm;

  /// The model subtracts the mean itself, so it takes pixels as 0 to 1.
  final bool normalises;

  /// The model's exporter fixes the preprocessing: letterbox and 0 to 1.
  final bool fixedInput;

  /// The model says it is an object detector.
  final bool detector;

  factory ModelSignature.parse(String text) =>
      ModelSignature.fromJson(decodeJsonObject(text));

  final String schemaVersion;
  final String modelName;
  final String modelPath;
  final int sizeBytes;
  final List<TensorSpec> inputs;
  final List<TensorSpec> outputs;
  final List<String> providers;

  /// `image`, `text` or `tensors`.
  final String suggestedMode;
  final ImageSpec? image;
  final TextSpec? text;
  final LabelsInfo? labels;
  final PlaygroundCapabilities capabilities;
  final List<String> warnings;
}

class Timings {
  const Timings({
    this.preprocess,
    this.inference,
    this.postprocess,
    this.total,
  });

  factory Timings.fromJson(Object? json) {
    final m = _map(json);
    return Timings(
      preprocess: _double(m['preprocess']),
      inference: _double(m['inference']),
      postprocess: _double(m['postprocess']),
      total: _double(m['total']),
    );
  }

  final double? preprocess;
  final double? inference;
  final double? postprocess;
  final double? total;
}

class FedTensor {
  const FedTensor({
    required this.name,
    required this.dtype,
    required this.shape,
  });

  factory FedTensor.fromJson(Object? json) {
    final m = _map(json);
    return FedTensor(
      name: _stringOr(m['name'], ''),
      dtype: _stringOr(m['dtype'], 'unknown'),
      shape: _shape(m['shape']),
    );
  }

  final String name;
  final String dtype;
  final List<Dim> shape;
}

class TensorStats {
  const TensorStats({
    this.min,
    this.max,
    this.mean,
    this.std,
    this.nanCount = 0,
    this.infCount = 0,
    this.exact = false,
  });

  static TensorStats? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    return TensorStats(
      min: _double(m['min']),
      max: _double(m['max']),
      mean: _double(m['mean']),
      std: _double(m['std']),
      nanCount: _int(m['nan_count']) ?? 0,
      infCount: _int(m['inf_count']) ?? 0,
      exact: _bool(m['exact']),
    );
  }

  /// Non-finite values arrive as NaN or infinity.
  final double? min;
  final double? max;
  final double? mean;
  final double? std;
  final int nanCount;
  final int infCount;

  /// False when the statistics cover only part of the tensor.
  final bool exact;
}

/// One output tensor, summarised: statistics and the first values only.
class OutputTensor {
  const OutputTensor({
    required this.name,
    required this.dtype,
    required this.shape,
    required this.stats,
    required this.firstValues,
    required this.valuesTruncated,
  });

  factory OutputTensor.fromJson(Object? json) {
    final m = _map(json);
    final dtype = _stringOr(m['dtype'], 'unknown');
    final isString = dtype == 'string';
    return OutputTensor(
      name: _stringOr(m['name'], ''),
      dtype: dtype,
      shape: _shape(m['shape']),
      stats: TensorStats.fromJson(m['stats']),
      firstValues: [
        for (final v in _list(m['first_values']))
          // A "nan" in a string tensor is just text.
          if (v is String && !isString) _double(v) ?? v else v,
      ],
      valuesTruncated: _bool(m['values_truncated']),
    );
  }

  final String name;
  final String dtype;
  final List<Dim> shape;

  /// Null for dtypes that cannot be summarised.
  final TensorStats? stats;

  /// At most 32. Numbers (NaN and infinities decoded), strings or booleans.
  final List<Object?> firstValues;
  final bool valuesTruncated;
}

class TopKEntry {
  const TopKEntry({required this.index, required this.score, this.label});

  factory TopKEntry.fromJson(Object? json) {
    final m = _map(json);
    return TopKEntry(
      index: _int(m['index']) ?? -1,
      label: _string(m['label']),
      score: _double(m['score']) ?? double.nan,
    );
  }

  final int index;

  /// Omitted by the worker when there are no labels.
  final String? label;
  final double score;
}

/// A detected object; the corners are fractions of the image.
class DetectionBox {
  const DetectionBox({
    required this.index,
    required this.label,
    required this.score,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  /// Null when the entry has no four corners.
  static DetectionBox? fromJson(Object? json) {
    final m = _map(json);
    final corners = [
      for (final v in _list(m['box']))
        if (v is num) v.toDouble(),
    ];
    if (corners.length != 4) return null;
    final index = _int(m['index']) ?? 0;
    return DetectionBox(
      index: index,
      label: _stringOr(m['label'], 'class $index'),
      score: (m['score'] as num?)?.toDouble() ?? 0,
      left: corners[0],
      top: corners[1],
      right: corners[2],
      bottom: corners[3],
    );
  }

  final int index;
  final String label;
  final double score;
  final double left, top, right, bottom;
}

class Prediction {
  const Prediction({
    required this.output,
    required this.kind,
    required this.softmaxApplied,
    required this.topK,
    this.boxes = const [],
    this.aspectRatio,
    this.raw = false,
  });

  factory Prediction.fromJson(Object? json) {
    final m = _map(json);
    return Prediction(
      output: _stringOr(m['output'], ''),
      kind: _stringOr(m['kind'], 'classification'),
      softmaxApplied: _bool(m['softmax_applied']),
      topK: [for (final e in _list(m['top_k'])) TopKEntry.fromJson(e)],
      boxes: [for (final e in _list(m['boxes'])) ?DetectionBox.fromJson(e)],
      raw: _bool(m['raw']),
      aspectRatio: switch (_list(m['image_size'])) {
        [final num width, final num height] when width > 0 && height > 0 =>
          width / height,
        _ => null,
      },
    );
  }

  final String output;
  final String kind;
  final bool softmaxApplied;
  final List<TopKEntry> topK;

  /// Set for a detection, with the image's width over its height.
  final List<DetectionBox> boxes;
  final double? aspectRatio;

  /// True when [boxes] are every candidate, best first, with overlaps kept:
  /// the client chooses the threshold, the overlap limit and the classes.
  final bool raw;

  bool get isDetection => kind == 'detection';

  Prediction withBoxes(List<DetectionBox> chosen) => Prediction(
    output: output,
    kind: kind,
    softmaxApplied: softmaxApplied,
    topK: topK,
    boxes: chosen,
    aspectRatio: aspectRatio,
    raw: raw,
  );
}

class TokenInfo {
  const TokenInfo({
    required this.ids,
    required this.tokens,
    required this.truncated,
  });

  static TokenInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final m = _map(json);
    return TokenInfo(
      ids: [for (final i in _list(m['ids'])) ?_int(i)],
      tokens: _strings(m['tokens']),
      truncated: _bool(m['truncated']),
    );
  }

  final List<int> ids;
  final List<String> tokens;
  final bool truncated;
}

/// The result of one `RunInference` call.
class InferenceResult {
  const InferenceResult({
    required this.provider,
    required this.timings,
    required this.inputs,
    required this.outputs,
    required this.predictions,
    required this.tokens,
    required this.notes,
    this.rawOutputs = const [],
  });

  factory InferenceResult.fromJson(Map<String, Object?> json) =>
      InferenceResult(
        provider: _stringOr(json['provider'], ''),
        timings: Timings.fromJson(json['timings_ms']),
        inputs: [for (final i in _list(json['inputs'])) FedTensor.fromJson(i)],
        outputs: [
          for (final o in _list(json['outputs'])) OutputTensor.fromJson(o),
        ],
        predictions: [
          for (final p in _list(json['predictions'])) Prediction.fromJson(p),
        ],
        tokens: TokenInfo.fromJson(json['tokens']),
        notes: _strings(json['notes']),
        rawOutputs: [
          for (final r in _list(json['raw_outputs'])) RawOutput.fromJson(r),
        ],
      );

  factory InferenceResult.parse(String text) =>
      InferenceResult.fromJson(decodeJsonObject(text));

  final String provider;
  final Timings timings;
  final List<FedTensor> inputs;
  final List<OutputTensor> outputs;
  final List<Prediction> predictions;

  /// Present in text mode only.
  final TokenInfo? tokens;
  final List<String> notes;

  /// The whole outputs, only when the run asked for them (`raw_outputs`).
  final List<RawOutput> rawOutputs;
}

/// One whole output tensor, as float32, for comparing two runs. [values] is
/// null when the runtime did not send it; [omitted] then says why.
class RawOutput {
  const RawOutput({
    required this.name,
    required this.dtype,
    required this.shape,
    this.values,
    this.omitted,
  });

  factory RawOutput.fromJson(Object? json) {
    final m = json is Map ? json.cast<String, Object?>() : <String, Object?>{};
    final data = m['f32_base64'];
    Float32List? values;
    if (data is String) {
      final bytes = base64Decode(data);
      // Copied, so the view is aligned whatever the decoder returned.
      values = Float32List.view(Uint8List.fromList(bytes).buffer);
    }
    return RawOutput(
      name: _stringOr(m['name'], ''),
      dtype: _stringOr(m['dtype'], ''),
      shape: [for (final d in _list(m['shape'])) (d as num).toInt()],
      values: values,
      omitted: m['omitted'] is String ? m['omitted'] as String : null,
    );
  }

  final String name;
  final String dtype;
  final List<int> shape;
  final Float32List? values;
  final String? omitted;
}

class CameraDevice {
  const CameraDevice({required this.index, required this.name});

  final int index;
  final String name;
}

class CameraList {
  const CameraList({required this.cameras, required this.problem});

  final List<CameraDevice> cameras;

  /// Why no camera can be used, as a sentence for the user; empty if fine.
  final String problem;
}

/// One streamed camera frame: a preview, predictions and timings, or an error
/// for a frame that failed (the stream continues).
class CameraFrameResult {
  const CameraFrameResult({
    required this.jpeg,
    required this.provider,
    required this.timings,
    required this.predictions,
    required this.timestampMs,
    this.error,
  });

  factory CameraFrameResult.fromParts({
    required List<int> jpeg,
    required String resultJson,
    required int timestampMs,
    required String error,
  }) {
    Map<String, Object?> json = const {};
    if (resultJson.isNotEmpty) {
      try {
        json = decodeJsonObject(resultJson);
      } on FormatException {
        json = const {};
      }
    }
    return CameraFrameResult(
      jpeg: jpeg is Uint8List ? jpeg : Uint8List.fromList(jpeg),
      provider: _stringOr(json['provider'], ''),
      timings: Timings.fromJson(json['timings_ms']),
      predictions: [
        for (final p in _list(json['predictions'])) Prediction.fromJson(p),
      ],
      timestampMs: timestampMs,
      error: error.isEmpty ? null : error,
    );
  }

  final Uint8List jpeg;
  final String provider;
  final Timings timings;
  final List<Prediction> predictions;
  final int timestampMs;
  final String? error;

  bool get hasImage => jpeg.isNotEmpty;
}
