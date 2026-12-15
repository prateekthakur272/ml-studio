/// Dart view of the model IR (`schemas/model-ir`). Tensor values are never
/// part of it.
library;

const supportedIrVersion = '1.0';

typedef _Json = Map<String, dynamic>;

List<T> _list<T>(Object? value, T Function(_Json) convert) => [
  for (final item in value as List? ?? const []) convert(item as _Json),
];

/// Metadata of an input, output, intermediate value or stored tensor.
class TensorInfo {
  TensorInfo.fromJson(_Json json)
    : name = json['name'] as String,
      shape = (json['shape'] as List?)?.cast<Object?>(),
      dtype = json['dtype'] as String,
      sourceDtype = json['source_dtype'] as String?,
      provenance = json['provenance'] as String,
      byteSize = json['byte_size'] as int?,
      external = json['external'] == true;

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

  String get shapeLabel => shape == null
      ? 'unknown shape'
      : '[${shape!.map((d) => d ?? '?').join(', ')}]';

  bool get isDynamic => shape?.any((d) => d is! int) ?? false;
}

class NodeAttribute {
  NodeAttribute.fromJson(_Json json)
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
  IrNode.fromJson(_Json json)
    : id = json['id'] as String,
      sourceId = json['source_id'] as String?,
      name = json['name'] as String,
      domain = json['domain'] as String,
      operator = json['operator'] as String,
      inputs = (json['inputs'] as List).cast<String>(),
      outputs = (json['outputs'] as List).cast<String>(),
      attributes = _list(json['attributes'], NodeAttribute.fromJson),
      supportLevel = json['support_level'] as String;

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
}

class IrEdge {
  IrEdge.fromJson(_Json json)
    : from = json['from'] as String,
      to = json['to'] as String,
      tensor = json['tensor'] as String;

  final String from;
  final String to;
  final String tensor;
}

class IrGraph {
  IrGraph.fromJson(_Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      parentNode = json['parent_node'] as String?,
      inputs = _list(json['inputs'], TensorInfo.fromJson),
      outputs = _list(json['outputs'], TensorInfo.fromJson),
      initializers = _list(json['initializers'], TensorInfo.fromJson),
      values = _list(json['values'], TensorInfo.fromJson),
      nodes = _list(json['nodes'], IrNode.fromJson),
      edges = _list(json['edges'], IrEdge.fromJson);

  final String id;
  final String name;
  final String? parentNode;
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
}

class ModelIr {
  ModelIr.fromJson(_Json json) : this._(_checked(json));

  ModelIr._(_Json model)
    : name = model['name'] as String,
      sourceFormat = model['source_format'] as String,
      framework = model['framework'] as String?,
      frameworkVersion = model['framework_version'] as String?,
      supportLevel = model['support_level'] as String,
      warnings = (model['warnings'] as List).cast<String>(),
      opsets = (model['opsets'] as Map).cast<String, int>(),
      graphs = _list(model['graphs'], IrGraph.fromJson);

  static _Json _checked(_Json json) {
    final version = json['schema_version'];
    if (version != supportedIrVersion) {
      throw FormatException('Unsupported model IR version: $version');
    }
    return json['model'] as _Json;
  }

  final String name;
  final String sourceFormat;
  final String? framework;
  final String? frameworkVersion;
  final String supportLevel;
  final List<String> warnings;
  final Map<String, int> opsets;

  /// The main graph is first; subgraphs follow.
  final List<IrGraph> graphs;
}
