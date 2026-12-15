import 'dart:ui';

import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'layout.dart';

enum SceneNodeKind { input, operator, output }

class SceneNode {
  const SceneNode({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.rect,
    this.index = 0,
    this.unknown = false,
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
}

/// A laid-out graph. Plain data, so it can be built in another isolate.
class GraphScene {
  const GraphScene(this.nodes, this.edges, this.bounds);

  final List<SceneNode> nodes;

  /// Pairs of indices into [nodes].
  final List<(int, int)> edges;
  final Rect bounds;

  int indexOf(String id) => nodes.indexWhere((n) => n.id == id);

  /// Graph inputs and outputs become nodes; stored weights do not.
  factory GraphScene.build(IrGraph graph) {
    final drafts = <(String, SceneNodeKind, String, String, int, bool)>[
      for (final (i, t) in graph.inputs.indexed)
        ('input:$i', SceneNodeKind.input, t.name, 'input', i, false),
      for (final (i, n) in graph.nodes.indexed)
        (
          n.id,
          SceneNodeKind.operator,
          n.operator,
          n.name,
          i,
          n.supportLevel == 'unknown',
        ),
      for (final (i, t) in graph.outputs.indexed)
        ('output:$i', SceneNodeKind.output, t.name, 'output', i, false),
    ];
    final position = {for (final (i, d) in drafts.indexed) d.$1: i};
    final producer = <String, int>{
      for (final (i, t) in graph.inputs.indexed) t.name: position['input:$i']!,
      for (final node in graph.nodes)
        for (final output in node.outputs)
          if (output.isNotEmpty) output: position[node.id]!,
    };
    final edges = <(int, int)>{
      for (final node in graph.nodes)
        for (final input in node.inputs)
          if (producer[input] case final from?) (from, position[node.id]!),
      for (final (i, t) in graph.outputs.indexed)
        if (producer[t.name] case final from?) (from, position['output:$i']!),
    }.toList();

    final corners = layeredLayout(drafts.length, edges);
    final nodes = [
      for (final (i, d) in drafts.indexed)
        SceneNode(
          id: d.$1,
          kind: d.$2,
          title: d.$3,
          subtitle: d.$4,
          index: d.$5,
          unknown: d.$6,
          rect: corners[i] & nodeSize,
        ),
    ];
    var bounds = nodes.isEmpty ? Rect.zero : nodes.first.rect;
    for (final node in nodes) {
      bounds = bounds.expandToInclude(node.rect);
    }
    return GraphScene(nodes, edges, bounds);
  }
}
