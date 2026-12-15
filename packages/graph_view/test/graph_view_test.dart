import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

/// [length] nodes in [width] parallel chains.
IrGraph synthetic(int length, {int width = 1}) {
  final nodes = [
    for (var i = 0; i < length; i++)
      {
        'id': 'main/n$i',
        'source_id': null,
        'name': 'n$i',
        'domain': 'ai.onnx',
        'operator': 'Relu',
        'inputs': [i < width ? 'x' : 't${i - width}'],
        'outputs': ['t$i'],
        'attributes': <Object>[],
        'support_level': i == 0 ? 'unknown' : 'full',
      },
  ];
  Map<String, Object?> tensor(String name) => {
    'name': name,
    'shape': [1],
    'dtype': 'float32',
    'source_dtype': 'FLOAT',
    'provenance': 'declared',
  };
  return IrGraph.fromJson({
    'id': 'main',
    'name': 'g',
    'parent_node': null,
    'inputs': [tensor('x')],
    'outputs': [tensor('t${length - 1}')],
    'nodes': nodes,
    'edges': <Object>[],
  });
}

void main() {
  test('places every node below its producers without overlap', () {
    final scene = GraphScene.build(synthetic(60, width: 3));
    expect(scene.nodes, hasLength(62));
    for (final (from, to) in scene.edges) {
      expect(scene.nodes[from].rect.bottom, lessThan(scene.nodes[to].rect.top));
    }
    for (final (i, a) in scene.nodes.indexed) {
      for (final b in scene.nodes.skip(i + 1)) {
        expect(a.rect.overlaps(b.rect), isFalse, reason: '${a.id} ${b.id}');
      }
    }
  });

  test('cycles do not hang the layout', () {
    final corners = layeredLayout(3, [(0, 1), (1, 2), (2, 1)]);
    expect(corners.map((c) => c.dy).toSet(), hasLength(3));
  });

  testWidgets('selects a node and fits large graphs', (tester) async {
    final viewport = GraphViewportController();
    final scene = GraphScene.build(synthetic(3));
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphCanvas(
            scene: scene,
            viewport: viewport,
            selectedId: null,
            onSelect: (id) => selected = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final node = scene.nodes[1];
    await tester.tapAt(node.rect.center * viewport.scale + viewport.offset);
    expect(selected, node.id);

    final before = viewport.scale;
    viewport.zoom(0.5);
    expect(viewport.scale, before * 0.5);
    viewport.pan(const Offset(900, 0));
    viewport.fit(scene);
    expect(viewport.scale, before);
  });

  testWidgets('drags to pan and scrolls to zoom in and out', (tester) async {
    final viewport = GraphViewportController();
    final scene = GraphScene.build(synthetic(3));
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

    final offsetBefore = viewport.offset;
    await tester.drag(find.byType(GraphCanvas), const Offset(80, 40));
    await tester.pumpAndSettle();
    expect(viewport.offset.dx, greaterThan(offsetBefore.dx));
    expect(viewport.offset.dy, greaterThan(offsetBefore.dy));

    // Mouse wheel scroll up zooms in; scroll down zooms out.
    final center = tester.getCenter(find.byType(GraphCanvas));
    final scale0 = viewport.scale;
    tester.binding.handlePointerEvent(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, -120)),
    );
    await tester.pump();
    expect(viewport.scale, greaterThan(scale0));

    final scaleAfterIn = viewport.scale;
    tester.binding.handlePointerEvent(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 240)),
    );
    await tester.pump();
    expect(viewport.scale, lessThan(scaleAfterIn));

    // Trackpad two-finger scroll zooms in and out without dragging the view.
    final trackpad = TestPointer(2, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(trackpad.panZoomStart(center));
    final offsetBeforeTrackpad = viewport.offset;
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(center, pan: const Offset(100, 0)),
    );
    expect(viewport.offset, offsetBeforeTrackpad);
    final scaleBeforePanZoom = viewport.scale;
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(center, pan: const Offset(0, 120)),
    );
    expect(viewport.scale, greaterThan(scaleBeforePanZoom));
    final scaleAfterTrackpadIn = viewport.scale;
    await tester.sendEventToBinding(
      trackpad.panZoomUpdate(center, pan: const Offset(0, -240)),
    );
    expect(viewport.scale, lessThan(scaleAfterTrackpadIn));
    await tester.sendEventToBinding(trackpad.panZoomEnd());
  });

  // Records timings; the bound only catches quadratic regressions.
  for (final (length, width) in [(1000, 4), (10000, 8), (50000, 16)]) {
    test('layout benchmark: $length nodes', () {
      final graph = synthetic(length, width: width);
      final watch = Stopwatch()..start();
      GraphScene.build(graph);
      // ignore: avoid_print
      print('layout $length nodes: ${watch.elapsedMilliseconds} ms');
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });
  }
}
