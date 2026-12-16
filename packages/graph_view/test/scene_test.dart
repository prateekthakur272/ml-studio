import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

Map<String, Object?> _tensor(
  String name,
  List<Object?> shape, {
  String provenance = 'declared',
}) => {
  'name': name,
  'shape': shape,
  'dtype': 'float32',
  'source_dtype': 'FLOAT',
  'provenance': provenance,
};

Map<String, Object?> _node(
  String id,
  String op,
  List<String> inputs,
  List<String> outputs, {
  List<Map<String, Object?>> attributes = const [],
  String support = 'full',
}) => {
  'id': id,
  'source_id': null,
  'name': id,
  'domain': 'ai.onnx',
  'operator': op,
  'inputs': inputs,
  'outputs': outputs,
  'attributes': attributes,
  'support_level': support,
};

/// x -> conv(w, b) -> relu -> add(x skip) -> y, plus an unconnected branch.
IrGraph _graph() => IrGraph.fromJson(
  {
    'id': 'main',
    'name': 'g',
    'parent_node': null,
    'inputs': [
      _tensor('x', ['batch', 3, 8, 8]),
    ],
    'outputs': [
      _tensor('y', ['batch', 4, 8, 8]),
    ],
    'initializers': [
      _tensor('w', [4, 3, 3, 3]),
      _tensor('b', [4]),
      _tensor('w2', [1]),
      _tensor('w3', [1]),
      _tensor('w4', [1]),
    ],
    'values': [
      _tensor('c', ['batch', 4, 8, 8], provenance: 'inferred'),
    ],
    'edges': <Object>[],
    'nodes': [
      _node(
        'main/n0',
        'Conv',
        ['x', 'w', 'b'],
        ['c'],
        attributes: [
          {
            'name': 'pads',
            'type': 'ints',
            'value': [1, 1, 1, 1],
          },
          {
            'name': 'kernel_shape',
            'type': 'ints',
            'value': [3, 3],
          },
          {'name': 'group', 'type': 'int', 'value': 1},
          {'name': 'extra', 'type': 'int', 'value': 9},
        ],
      ),
      _node('main/n1', 'Relu', ['c'], ['r']),
      _node('main/n2', 'Add', ['r', 'x'], ['y']),
      _node(
        'main/n3',
        'Mystery',
        ['c', 'w2', 'w3', 'w4', 'b'],
        ['z'],
        support: 'unknown',
      ),
    ],
  },
  {
    'ai.onnx:Conv': OperatorInfo.fromJson({
      'since_version': 11,
      'doc': 'd',
      'inputs': [
        {'name': 'X', 'option': 'single'},
        {'name': 'W', 'option': 'single'},
        {'name': 'B', 'option': 'optional'},
      ],
      'outputs': <Object>[],
    }),
  },
);

void main() {
  test('nodes carry category, key attributes and weight rows', () {
    final scene = GraphScene.build(_graph());
    final conv = scene.nodes[scene.indexOf('main/n0')];
    expect(conv.category, OperatorCategory.convolution);
    expect(conv.summary, 'kernel_shape 3×3 · pads 1×1×1×1 · group 1');
    expect(
      [for (final w in conv.weights) (w.label, w.name, w.shape)],
      [('W', 'w', '4×3×3×3'), ('B', 'b', '4')],
    );
    final relu = scene.nodes[scene.indexOf('main/n1')];
    expect(relu.hasSummary, isFalse);
    expect(relu.rect.height, nodeSize.height);
    expect(conv.rect.height, greaterThan(relu.rect.height));
    expect(scene.nodes[0].category, isNull);

    final unknown = scene.nodes[scene.indexOf('main/n3')];
    expect(unknown.unknown, isTrue);
    expect(unknown.weights, hasLength(maxWeightRows));
    expect(unknown.hiddenWeights, 1);
    expect(unknown.category, OperatorCategory.other);
  });

  test('edges carry dtype and shape labels, marking inferred shapes', () {
    final scene = GraphScene.build(_graph());
    final input = scene.indexOf('input:0');
    final conv = scene.indexOf('main/n0');
    final relu = scene.indexOf('main/n1');
    final labelOf = {
      for (final (i, (a, b)) in scene.edges.indexed)
        (a, b): scene.edgeLabels[i],
    };
    expect(labelOf[(input, conv)]?.text, 'float32 batch×3×8×8');
    expect(labelOf[(input, conv)]?.inferred, isFalse);
    expect(labelOf[(conv, relu)]?.text, 'float32 batch×4×8×8');
    expect(labelOf[(conv, relu)]?.inferred, isTrue);
  });

  test('horizontal layout runs left to right without overlap', () {
    final scene = GraphScene.build(_graph(), horizontal: true);
    expect(scene.horizontal, isTrue);
    for (final (from, to) in scene.edges) {
      expect(scene.nodes[from].rect.right, lessThan(scene.nodes[to].rect.left));
    }
    for (final (i, a) in scene.nodes.indexed) {
      for (final b in scene.nodes.skip(i + 1)) {
        expect(a.rect.overlaps(b.rect), isFalse, reason: '${a.id} ${b.id}');
      }
    }
  });

  test('lineage splits into upstream and downstream', () {
    final scene = GraphScene.build(_graph());
    final input = scene.indexOf('input:0');
    final conv = scene.indexOf('main/n0');
    final relu = scene.indexOf('main/n1');
    final add = scene.indexOf('main/n2');
    final output = scene.indexOf('output:0');
    expect(scene.upstream(relu), {input, conv});
    expect(scene.downstream(relu), {add, output});
    expect(scene.lineage(relu), {input, conv, relu, add, output});
    expect(scene.downstream(output), isEmpty);
  });

  test('arrow keys follow edges and move within a layer', () {
    final scene = GraphScene.build(_graph());
    final input = scene.indexOf('input:0');
    final conv = scene.indexOf('main/n0');
    final relu = scene.indexOf('main/n1');
    final unknown = scene.indexOf('main/n3');
    expect(scene.neighbour(conv, GraphDirection.down), anyOf(relu, unknown));
    expect(scene.neighbour(conv, GraphDirection.up), input);
    expect(scene.neighbour(input, GraphDirection.up), isNull);
    final sideways = scene.neighbour(relu, GraphDirection.right);
    final back = scene.neighbour(relu, GraphDirection.left);
    expect({sideways, back}.whereType<int>(), isNotEmpty);
    expect(
      scene.nodes[(sideways ?? back)!].rect.top,
      scene.nodes[relu].rect.top,
    );

    final horizontal = GraphScene.build(_graph(), horizontal: true);
    final hc = horizontal.indexOf('main/n0');
    expect(
      horizontal.neighbour(hc, GraphDirection.left),
      horizontal.indexOf('input:0'),
    );
  });

  testWidgets('paints labels, focus and responds to keys', (tester) async {
    final viewport = GraphViewportController();
    final scene = GraphScene.build(_graph());
    final navigated = <GraphDirection>[];
    String? selected = 'main/n0';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            scene: scene,
            viewport: viewport,
            selectedId: selected,
            onSelect: (id) => selected = id,
            focus: scene.lineage(scene.indexOf('main/n0')),
            showEdgeLabels: true,
            onNavigate: navigated.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    viewport.zoom(2);
    await tester.pump();

    await tester.tapAt(tester.getCenter(find.byType(GraphCanvas)));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(navigated, [GraphDirection.down, GraphDirection.left]);

    final scale = viewport.scale;
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    expect(viewport.scale, greaterThan(scale));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    expect(viewport.scale, lessThanOrEqualTo(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(selected, isNull);
  });

  testWidgets('ensureVisible pans only when the node is out of view', (
    tester,
  ) async {
    final viewport = GraphViewportController();
    final scene = GraphScene.build(_graph());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            scene: scene,
            viewport: viewport,
            selectedId: null,
            onSelect: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = scene.nodes[scene.indexOf('main/n1')].rect;

    final before = viewport.offset;
    viewport.ensureVisible(target);
    expect(viewport.offset, before);

    viewport.pan(const Offset(5000, 5000));
    viewport.ensureVisible(target);
    final centre = target.center * viewport.scale + viewport.offset;
    expect((Offset.zero & viewport.size).contains(centre), isTrue);
  });
}
