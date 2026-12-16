import 'dart:math';
import 'dart:ui';

import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'layout.dart';
import 'node_summary.dart';

enum SceneNodeKind { input, operator, output }

enum GraphDirection { up, down, left, right }

/// Stored weights attached to a node, drawn as a small row.
class SceneWeight {
  const SceneWeight({
    required this.label,
    required this.name,
    required this.shape,
  });

  /// The schema's name for the input (`W`), or empty.
  final String label;
  final String name;

  /// For example `64×3×7×7`.
  final String shape;
}

/// What an edge's tensor looks like, for the optional edge label.
class EdgeLabel {
  const EdgeLabel(this.text, {this.inferred = false});

  final String text;

  /// The shape was inferred, not declared in the file.
  final bool inferred;
}

const _headerHeight = 24.0;
const _lineHeight = 16.0;
const _weightHeight = 15.0;
const maxWeightRows = 3;

class SceneNode {
  const SceneNode({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.rect,
    this.index = 0,
    this.unknown = false,
    this.category,
    this.summary = '',
    this.weights = const [],
    this.hiddenWeights = 0,
  });

  final String id;
  final SceneNodeKind kind;
  final String title;
  final String subtitle;
  final Rect rect;

  /// Position in `IrGraph.inputs`, `.nodes` or `.outputs`, by [kind].
  final int index;

  /// The operator is not recognised.
  final bool unknown;

  /// Null for graph inputs and outputs.
  final OperatorCategory? category;

  /// Key attributes on one line; empty when there are none.
  final String summary;
  final List<SceneWeight> weights;

  /// Weights beyond [maxWeightRows], shown as a count.
  final int hiddenWeights;

  bool get hasSummary => summary.isNotEmpty;
}

String shapeText(TensorInfo tensor) {
  final dims = tensor.shape;
  if (dims == null) return '?';
  if (dims.isEmpty) return 'scalar';
  return dims.map((d) => d ?? '?').join('×');
}

/// A laid-out graph. Plain data, so it can be built in another isolate.
class GraphScene {
  GraphScene(
    this.nodes,
    this.edges,
    this.bounds, {
    List<EdgeLabel?>? edgeLabels,
    this.horizontal = false,
  }) : edgeLabels = edgeLabels ?? List.filled(edges.length, null);

  final List<SceneNode> nodes;

  /// Pairs of indices into [nodes].
  final List<(int, int)> edges;

  /// One per edge: the tensor it carries, when known.
  final List<EdgeLabel?> edgeLabels;
  final Rect bounds;

  /// Layers run left to right instead of top to bottom.
  final bool horizontal;

  int indexOf(String id) => nodes.indexWhere((n) => n.id == id);

  late final List<List<int>> successors = _adjacency(forward: true);
  late final List<List<int>> predecessors = _adjacency(forward: false);

  List<List<int>> _adjacency({required bool forward}) {
    final result = List.generate(nodes.length, (_) => <int>[]);
    for (final (from, to) in edges) {
      if (forward) {
        result[from].add(to);
      } else {
        result[to].add(from);
      }
    }
    return result;
  }

  /// [index] with everything it depends on (upstream) and everything that
  /// depends on it (downstream).
  Set<int> lineage(int index) => {
    index,
    ..._reach(index, predecessors),
    ..._reach(index, successors),
  };

  Set<int> upstream(int index) => _reach(index, predecessors);
  Set<int> downstream(int index) => _reach(index, successors);

  static Set<int> _reach(int start, List<List<int>> next) {
    final seen = <int>{};
    final stack = [start];
    while (stack.isNotEmpty) {
      for (final n in next[stack.removeLast()]) {
        if (seen.add(n)) stack.add(n);
      }
    }
    seen.remove(start);
    return seen;
  }

  /// The node an arrow key leads to from [from], or null. Keys along the layer
  /// direction follow edges; the others move within the same layer.
  int? neighbour(int from, GraphDirection direction) {
    final here = nodes[from].rect.center;
    final alongKeys = horizontal
        ? (backward: GraphDirection.left, forward: GraphDirection.right)
        : (backward: GraphDirection.up, forward: GraphDirection.down);
    double crossOf(int n) =>
        horizontal ? nodes[n].rect.center.dy : nodes[n].rect.center.dx;
    final crossHere = horizontal ? here.dy : here.dx;

    int? closest(Iterable<int> candidates) {
      int? best;
      var bestDistance = double.infinity;
      for (final n in candidates) {
        final distance = (crossOf(n) - crossHere).abs();
        if (distance < bestDistance) {
          best = n;
          bestDistance = distance;
        }
      }
      return best;
    }

    if (direction == alongKeys.backward) return closest(predecessors[from]);
    if (direction == alongKeys.forward) return closest(successors[from]);

    final towardsEnd =
        direction == GraphDirection.right || direction == GraphDirection.down;
    final layerCoordinate = horizontal
        ? nodes[from].rect.left
        : nodes[from].rect.top;
    return closest([
      for (var n = 0; n < nodes.length; n++)
        if (n != from &&
            (horizontal ? nodes[n].rect.left : nodes[n].rect.top) ==
                layerCoordinate &&
            (towardsEnd ? crossOf(n) > crossHere : crossOf(n) < crossHere))
          n,
    ]);
  }

  /// Graph inputs and outputs become nodes; stored weights become rows on the
  /// nodes that read them.
  factory GraphScene.build(IrGraph graph, {bool horizontal = false}) {
    final drafts = <_Draft>[
      for (final (i, t) in graph.inputs.indexed)
        _Draft('input:$i', SceneNodeKind.input, t.name, 'input', i),
      for (final (i, n) in graph.nodes.indexed) _operatorDraft(n, i, graph),
      for (final (i, t) in graph.outputs.indexed)
        _Draft('output:$i', SceneNodeKind.output, t.name, 'output', i),
    ];
    final position = {for (final (i, d) in drafts.indexed) d.id: i};
    final producer = <String, int>{
      for (final (i, t) in graph.inputs.indexed) t.name: position['input:$i']!,
      for (final node in graph.nodes)
        for (final output in node.outputs)
          if (output.isNotEmpty) output: position[node.id]!,
    };
    final carried = <(int, int), List<String>>{};
    void connect(String tensor, int to) {
      if (producer[tensor] case final from?) {
        final names = carried[(from, to)] ??= [];
        if (!names.contains(tensor)) names.add(tensor);
      }
    }

    for (final node in graph.nodes) {
      for (final input in node.inputs) {
        connect(input, position[node.id]!);
      }
    }
    for (final (i, t) in graph.outputs.indexed) {
      connect(t.name, position['output:$i']!);
    }
    final edges = carried.keys.toList();
    final labels = [for (final key in edges) _edgeLabel(graph, carried[key]!)];

    final sizes = [for (final d in drafts) d.size];
    final corners = layeredLayout(
      drafts.length,
      edges,
      sizes: sizes,
      horizontal: horizontal,
    );
    final nodes = [
      for (final (i, d) in drafts.indexed)
        SceneNode(
          id: d.id,
          kind: d.kind,
          title: d.title,
          subtitle: d.subtitle,
          index: d.index,
          unknown: d.unknown,
          category: d.category,
          summary: d.summary,
          weights: d.weights,
          hiddenWeights: d.hiddenWeights,
          rect: corners[i] & sizes[i],
        ),
    ];
    var bounds = nodes.isEmpty ? Rect.zero : nodes.first.rect;
    for (final node in nodes) {
      bounds = bounds.expandToInclude(node.rect);
    }
    return GraphScene(
      nodes,
      edges,
      bounds,
      edgeLabels: labels,
      horizontal: horizontal,
    );
  }

  static _Draft _operatorDraft(IrNode node, int index, IrGraph graph) {
    final weights = <SceneWeight>[
      for (final (i, name) in node.inputs.indexed)
        if (graph.parameterNames.contains(name))
          SceneWeight(
            label: node.schema?.inputName(i) ?? '',
            name: name,
            shape: shapeText(graph.tensors[name]!),
          ),
    ];
    return _Draft(
      node.id,
      SceneNodeKind.operator,
      node.operator,
      node.name,
      index,
      unknown: node.supportLevel == 'unknown',
      category: node.category,
      summary: attributeSummary(node),
      weights: weights.take(maxWeightRows).toList(),
      hiddenWeights: max(0, weights.length - maxWeightRows),
    );
  }

  static EdgeLabel? _edgeLabel(IrGraph graph, List<String> tensors) {
    final first = graph.tensors[tensors.first];
    final extra = tensors.length > 1 ? ' +${tensors.length - 1}' : '';
    if (first == null) return EdgeLabel('${tensors.first}$extra');
    final shape = first.shape == null ? '' : ' ${shapeText(first)}';
    return EdgeLabel(
      '${first.dtype}$shape$extra',
      inferred: first.provenance == 'inferred',
    );
  }
}

class _Draft {
  _Draft(
    this.id,
    this.kind,
    this.title,
    this.subtitle,
    this.index, {
    this.unknown = false,
    this.category,
    this.summary = '',
    this.weights = const [],
    this.hiddenWeights = 0,
  });

  final String id;
  final SceneNodeKind kind;
  final String title;
  final String subtitle;
  final int index;
  final bool unknown;
  final OperatorCategory? category;
  final String summary;
  final List<SceneWeight> weights;
  final int hiddenWeights;

  Size get size {
    if (kind != SceneNodeKind.operator) return nodeSize;
    final rows = weights.length + (hiddenWeights > 0 ? 1 : 0);
    final height =
        _headerHeight +
        _lineHeight +
        (summary.isEmpty ? 0 : _lineHeight) +
        rows * _weightHeight +
        (rows > 0 ? 4 : 0) +
        4;
    return Size(nodeSize.width, max(nodeSize.height, height));
  }
}
