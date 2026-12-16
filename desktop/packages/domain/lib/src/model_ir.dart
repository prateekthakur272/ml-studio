/// Dart view of the model IR (`contracts/schemas/model-ir`). Tensor values are never
/// part of it.
library;

import 'operator_category.dart';

/// 1.1 only adds optional fields to 1.0, so both are read the same way.
const supportedIrVersions = {'1.0', '1.1'};

typedef JsonMap = Map<String, dynamic>;

List<T> _list<T>(Object? value, T Function(JsonMap) convert) => [
  for (final item in value as List? ?? const []) convert(item as JsonMap),
];

/// Value statistics computed by the worker; the app never reads tensor data.
class TensorStats {
  TensorStats.fromJson(JsonMap json)
    : status = json['status'] as String,
      reason = json['reason'] as String?,
      elementCount = json['element_count'] as int,
      analyzedCount = json['analyzed_count'] as int? ?? 0,
      min = json['min'] as num?,
      max = json['max'] as num?,
      mean = json['mean'] as num?,
      std = json['std'] as num?,
      nonFiniteCount =
          json['non_finite_count'] as int? ??
          json['nonfinite_count'] as int? ??
          0,
      firstValues =
          (json['first_values'] as List?)?.cast<Object?>() ?? const [];

  /// `exact` (every element), `partial` (a leading part) or `unavailable`.
  final String status;
  final String? reason;
  final int elementCount;
  final int analyzedCount;
  final num? min;
  final num? max;
  final num? mean;
  final num? std;
  final int nonFiniteCount;

  /// Numbers, or strings for values JSON cannot hold (`nan`, `inf`).
  final List<Object?> firstValues;

  bool get isExact => status == 'exact';
  bool get isUnavailable => status == 'unavailable';
}

/// A JSON object with string keys, or an empty map for anything else.
Map<String, Object?> _object(Object? value) => value is Map
    ? {for (final e in value.entries) '${e.key}': e.value}
    : const {};

/// Quantization parameters of a tensor (IR 1.1, optional). Every field is
/// parsed defensively: a per-tensor value and a per-axis list are both read.
class TensorQuantization {
  const TensorQuantization({
    this.scheme,
    this.scales = const [],
    this.zeroPoints = const [],
    this.axis,
  });

  /// Null when [value] is not an object or carries nothing readable.
  static TensorQuantization? fromJson(Object? value) {
    if (value is! Map) return null;
    final json = _object(value);
    List<num> numbers(Object? v) => [
      for (final item in v is List ? v : [v])
        if (item is num) item,
    ];
    final scheme = json['scheme'];
    final axis = json['axis'];
    final result = TensorQuantization(
      scheme: scheme is String ? scheme : null,
      scales: numbers(json['scale']),
      zeroPoints: numbers(json['zero_point']),
      axis: axis is int ? axis : null,
    );
    return result.scheme == null &&
            result.scales.isEmpty &&
            result.zeroPoints.isEmpty
        ? null
        : result;
  }

  final String? scheme;
  final List<num> scales;
  final List<num> zeroPoints;
  final int? axis;

  /// One line, such as `affine, scale 0.0039, zero point -128`.
  String get summary => [
    scheme ?? 'quantized',
    if (scales.length == 1)
      'scale ${scales.single}'
    else if (scales.length > 1)
      '${scales.length} scales',
    if (zeroPoints.length == 1)
      'zero point ${zeroPoints.single}'
    else if (zeroPoints.length > 1)
      '${zeroPoints.length} zero points',
    if (axis != null && scales.length > 1) 'axis $axis',
  ].join(', ');
}

/// Metadata of an input, output, intermediate value or stored tensor.
class TensorInfo {
  TensorInfo.fromJson(JsonMap json)
    : name = json['name'] as String,
      shape = (json['shape'] as List?)?.cast<Object?>(),
      dtype = json['dtype'] as String,
      sourceDtype = json['source_dtype'] as String?,
      provenance = json['provenance'] as String? ?? 'unknown',
      byteSize = json['byte_size'] as int?,
      external = json['external'] == true,
      quantization = TensorQuantization.fromJson(json['quantization']),
      group = json['group'] is String ? json['group'] as String : null,
      stats = json['stats'] == null
          ? null
          : TensorStats.fromJson(json['stats'] as JsonMap);

  final String name;

  /// Null when the rank is unknown. Each entry is an `int` (fixed), a
  /// `String` (symbolic) or null (unknown).
  final List<Object?>? shape;
  final String dtype;
  final String? sourceDtype;

  /// `declared`, `inferred` or `unknown`.
  final String provenance;
  final int? byteSize;
  final bool external;
  final TensorQuantization? quantization;

  /// Dotted prefix of the name, for display (IR 1.1, optional).
  final String? group;

  /// Only stored tensors (initializers, tensor attributes) have statistics.
  final TensorStats? stats;

  /// Null when the shape is unknown or has symbolic dimensions.
  int? get elementCount {
    final dims = shape;
    if (dims == null || dims.any((d) => d is! int)) return null;
    return dims.fold<int>(1, (total, d) => total * (d as int));
  }

  String get shapeLabel => shape == null
      ? 'unknown shape'
      : '[${shape!.map((d) => d ?? '?').join(', ')}]';

  bool get isDynamic => shape?.any((d) => d is! int) ?? false;
}

/// A formal input or output of an operator schema.
class OperatorParameter {
  OperatorParameter.fromJson(JsonMap json)
    : name = json['name'] as String,
      option = json['option'] as String? ?? 'single',
      description = json['description'] as String? ?? '';

  final String name;

  /// `single`, `optional` or `variadic`.
  final String option;
  final String description;
}

/// Documentation of an operator at the model's opset version.
class OperatorInfo {
  OperatorInfo.fromJson(JsonMap json)
    : sinceVersion = json['since_version'] as int,
      doc = json['doc'] as String,
      deprecated = json['deprecated'] == true,
      inputs = _list(json['inputs'], OperatorParameter.fromJson),
      outputs = _list(json['outputs'], OperatorParameter.fromJson),
      attributeDocs = {
        for (final e in (json['attributes'] as Map? ?? const {}).entries)
          e.key as String: (e.value as JsonMap)['description'] as String? ?? '',
      },
      requiredAttributes = {
        for (final e in (json['attributes'] as Map? ?? const {}).entries)
          if ((e.value as JsonMap)['required'] == true) e.key as String,
      };

  final int sinceVersion;
  final String doc;
  final bool deprecated;
  final List<OperatorParameter> inputs;
  final List<OperatorParameter> outputs;
  final Map<String, String> attributeDocs;
  final Set<String> requiredAttributes;

  static String? _formal(List<OperatorParameter> list, int index) {
    if (index < list.length) return list[index].name;
    return list.isNotEmpty && list.last.option == 'variadic'
        ? list.last.name
        : null;
  }

  /// The schema's name for the [index]th input, such as `W` for a convolution.
  String? inputName(int index) => _formal(inputs, index);
  String? outputName(int index) => _formal(outputs, index);

  /// The first paragraph of [doc].
  String get summary => doc.split(RegExp(r'\n\s*\n')).first.trim();
}

class NodeAttribute {
  NodeAttribute.fromJson(JsonMap json)
    : name = json['name'] as String,
      type = json['type'] as String,
      value = json['value'],
      totalItems = json['total_items'] as int?,
      graphIds = (json['graph_ids'] as List?)?.cast<String>() ?? const [];

  final String name;
  final String type;
  final Object? value;

  /// Set when a long list was cut short.
  final int? totalItems;
  final List<String> graphIds;
}

class IrNode {
  IrNode.fromJson(JsonMap json, [this.schema])
    : id = json['id'] as String,
      sourceId = json['source_id'] as String?,
      name = json['name'] as String,
      domain = json['domain'] as String,
      operator = json['operator'] as String,
      inputs = (json['inputs'] as List).cast<String>(),
      outputs = (json['outputs'] as List).cast<String>(),
      attributes = _list(json['attributes'], NodeAttribute.fromJson),
      supportLevel = json['support_level'] as String,
      docString = json['doc_string'] as String? ?? '';

  final String id;

  /// The node name in the source file, if it had one.
  final String? sourceId;
  final String name;
  final String domain;
  final String operator;
  final List<String> inputs;
  final List<String> outputs;
  final List<NodeAttribute> attributes;

  /// `full`, `partial` or `unknown`.
  final String supportLevel;
  final String docString;

  /// Null for unknown operators and models read from IR 1.0.
  final OperatorInfo? schema;

  OperatorCategory get category => OperatorCategory.of(operator);
}

class IrEdge {
  IrEdge.fromJson(JsonMap json)
    : from = json['from'] as String,
      to = json['to'] as String,
      tensor = json['tensor'] as String;

  final String from;
  final String to;
  final String tensor;
}

class IrGraph {
  IrGraph.fromJson(
    JsonMap json, [
    Map<String, OperatorInfo> operators = const {},
  ]) : id = json['id'] as String,
       name = json['name'] as String,
       parentNode = json['parent_node'] as String?,
       inputs = _list(json['inputs'], TensorInfo.fromJson),
       outputs = _list(json['outputs'], TensorInfo.fromJson),
       initializers = _list(json['initializers'], TensorInfo.fromJson),
       values = _list(json['values'], TensorInfo.fromJson),
       docString = json['doc_string'] as String? ?? '',
       nodes = [
         for (final node
             in (json['nodes'] as List? ?? const []).cast<JsonMap>())
           IrNode.fromJson(
             node,
             operators['${node['domain']}:${node['operator']}'],
           ),
       ],
       edges = _list(json['edges'], IrEdge.fromJson);

  final String id;
  final String name;
  final String? parentNode;
  final String docString;
  final List<TensorInfo> inputs;
  final List<TensorInfo> outputs;
  final List<TensorInfo> initializers;
  final List<TensorInfo> values;
  final List<IrNode> nodes;
  final List<IrEdge> edges;

  /// Every tensor this graph describes, by name.
  late final Map<String, TensorInfo> tensors = {
    for (final t in [...values, ...outputs, ...inputs, ...initializers])
      t.name: t,
  };
  late final Set<String> parameterNames = {
    for (final t in initializers) t.name,
  };

  /// The node that produces each tensor.
  late final Map<String, IrNode> producers = {
    for (final node in nodes)
      for (final output in node.outputs)
        if (output.isNotEmpty) output: node,
  };

  /// The nodes that read each tensor.
  late final Map<String, List<IrNode>> consumers = () {
    final result = <String, List<IrNode>>{};
    for (final node in nodes) {
      for (final input in node.inputs.toSet()) {
        if (input.isNotEmpty) (result[input] ??= []).add(node);
      }
    }
    return result;
  }();

  /// Node count per operator type, most frequent first.
  late final List<MapEntry<String, int>> operatorCounts = () {
    final counts = <String, int>{};
    for (final node in nodes) {
      counts[node.operator] = (counts[node.operator] ?? 0) + 1;
    }
    return counts.entries.toList()..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  }();

  /// Elements and bytes held by stored tensors; unknown sizes count as zero.
  late final (int, int) parameterTotals = () {
    var count = 0;
    var bytes = 0;
    for (final tensor in initializers) {
      count += tensor.elementCount ?? 0;
      bytes += tensor.byteSize ?? 0;
    }
    return (count, bytes);
  }();
}

class ModelIr {
  ModelIr.fromJson(JsonMap json) : this._(_checked(json));

  ModelIr._(JsonMap model) : this._read(model, _operatorsOf(model));

  ModelIr._read(JsonMap model, this.operators)
    : name = model['name'] as String,
      sourceFormat = model['source_format'] as String,
      framework = model['framework'] as String?,
      frameworkVersion = model['framework_version'] as String?,
      irVersion = model['ir_version'] as int?,
      modelVersion = model['model_version'] as int?,
      docString = model['doc_string'] as String? ?? '',
      metadataProps = (model['metadata_props'] as Map? ?? const {})
          .cast<String, String>(),
      supportLevel = model['support_level'] as String,
      warnings = (model['warnings'] as List? ?? const []).cast<String>(),
      opsets = (model['opsets'] as Map? ?? const {}).cast<String, int>(),
      formatDetails = _object(model['format_details']),
      graphs = [
        for (final graph in model['graphs'] as List)
          IrGraph.fromJson(graph as JsonMap, operators),
      ];

  static Map<String, OperatorInfo> _operatorsOf(JsonMap model) => {
    for (final e in (model['operators'] as Map? ?? const {}).entries)
      e.key as String: OperatorInfo.fromJson(e.value as JsonMap),
  };

  static JsonMap _checked(JsonMap json) {
    final version = json['schema_version'];
    if (!supportedIrVersions.contains(version)) {
      throw FormatException('Unsupported model IR version: $version');
    }
    return json['model'] as JsonMap;
  }

  final String name;
  final String sourceFormat;
  final String? framework;
  final String? frameworkVersion;
  final int? irVersion;
  final int? modelVersion;
  final String docString;
  final Map<String, String> metadataProps;
  final String supportLevel;
  final List<String> warnings;
  final Map<String, int> opsets;

  /// Format-specific facts (IR 1.1, optional); empty when absent.
  final Map<String, Object?> formatDetails;

  /// Operator documentation by `domain:Operator`; empty for IR 1.0.
  final Map<String, OperatorInfo> operators;

  /// The main graph is first; subgraphs follow.
  final List<IrGraph> graphs;

  /// The opset version that applies to [domain], if the model imports it.
  int? opsetOf(String domain) => opsets[domain];
}
