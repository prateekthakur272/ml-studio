import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/persistence/workspace_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/model_view.dart';
import 'package:ml_studio_desktop/features/models/model_view_controller.dart';
import 'package:ml_studio_desktop/features/models/node_inspector.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import 'model_fixture.dart';

Future<ModelViewController> pumpModel(
  WidgetTester tester, {
  String version = '1.1',
  bool docs = true,
}) async {
  tester.view.physicalSize = const Size(1500, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ModelViewController(
    () async => sampleBytes(version: version, docs: docs),
  );
  addTearDown(controller.dispose);
  await tester.runAsync(controller.load);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            Expanded(child: ModelView(controller: controller)),
            SizedBox(width: 340, child: NodeInspector(controller: controller)),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// Selects a node and lets the inspector rebuild.
Future<void> select(
  WidgetTester tester,
  ModelViewController controller,
  String id,
) async {
  controller.select(id);
  await tester.pumpAndSettle();
}

void main() {
  viewRestoreTests();
  group('model properties', () {
    testWidgets('list format, metadata, parameters and operators', (
      tester,
    ) async {
      await pumpModel(tester);
      expect(find.text('MODEL PROPERTIES'), findsOneWidget);
      expect(find.text('pytorch 2.1'), findsOneWidget);
      expect(find.text('A model for tests.'), findsOneWidget);
      expect(find.text('version 17'), findsOneWidget);
      expect(find.text('author'), findsOneWidget);
      expect(find.text('tests'), findsOneWidget);
      // 108 + 4 elements, 8 bytes of declared size.
      expect(find.textContaining('112 · 8 B'), findsWidgets);
      expect(find.text('GRAPH INPUTS'), findsOneWidget);
      expect(find.byKey(const ValueKey('histogram-Conv')), findsOneWidget);
    });

    testWidgets('operator histogram filters the graph and clears again', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      expect(find.text('8 node(s)'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('histogram-Relu')));
      await tester.tap(find.byKey(const ValueKey('histogram-Relu')));
      await tester.pumpAndSettle();
      expect(controller.operatorFilter, 'Relu');
      expect(find.text('1 node(s)'), findsOneWidget);
      expect(controller.focus, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('histogram-Relu')));
      await tester.pumpAndSettle();
      expect(controller.operatorFilter, isNull);
      expect(find.text('8 node(s)'), findsOneWidget);
    });

    testWidgets('graph inputs are selectable from the model panel', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      await tester.tap(find.text('x').last);
      await tester.pumpAndSettle();
      expect(controller.selectedId, 'input:0');
      expect(find.text('CONNECTED TO'), findsOneWidget);
    });
  });

  group('node properties', () {
    testWidgets('show operator, opset, documentation and attributes', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      await select(tester, controller, 'main/n0');
      expect(find.text('NODE PROPERTIES'), findsOneWidget);
      expect(find.text('ai.onnx · opset 17'), findsOneWidget);
      expect(find.text('17 (operator since 11)'), findsOneWidget);
      expect(find.text('conv'), findsWidgets);
      expect(find.text('main/n0'), findsOneWidget);
      expect(find.text('since opset 11'), findsOneWidget);
      expect(find.text('Applies a convolution.'), findsOneWidget);
      expect(find.text('Details follow here.'), findsNothing);
      await tester.tap(find.text('Show full documentation'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Details follow here.'), findsOneWidget);
      expect(find.text('kernel_shape'), findsOneWidget);
      expect(find.text('[3, 3]'), findsOneWidget);
    });

    testWidgets('long attribute lists expand on demand', (tester) async {
      final controller = await pumpModel(tester);
      await select(tester, controller, 'main/n0');
      expect(find.text('[1, 2, 3, 4, 5, 6, 7, 8, …]'), findsOneWidget);
      await tester.tap(find.textContaining('Show all'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('9, 10, 11, 12]', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Show fewer'), findsOneWidget);
    });

    testWidgets('inputs show formal names and labelled value statistics', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      await select(tester, controller, 'main/n0');
      expect(find.text('W'), findsWidgets);
      expect(find.text('parameter'), findsNWidgets(2));
      expect(find.text('EXACT'), findsOneWidget);
      expect(find.text('108 elements'), findsOneWidget);
      expect(find.text('0.125'), findsOneWidget);
      expect(find.text('PARTIAL'), findsOneWidget);
      expect(find.textContaining('2 analysed'), findsOneWidget);
      expect(
        find.text('Only the first 2 of 4 elements were analysed.'),
        findsOneWidget,
      );
      // Provenance stays visible on every tensor.
      expect(find.textContaining('declared'), findsWidgets);
    });

    testWidgets('tensor links select the producer and consumers', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      await select(tester, controller, 'main/n1');
      await tester.tap(find.textContaining('from Conv'));
      await tester.pumpAndSettle();
      expect(controller.selectedId, 'main/n0');

      // The Conv output goes to Relu and MaxPool.
      final scrollable = find.descendant(
        of: find.byType(NodeInspector),
        matching: find.byType(ListView),
      );
      final toMaxPool = find.textContaining('to MaxPool');
      final toRelu = find.textContaining('to Relu', skipOffstage: false);
      for (var i = 0; i < 10 && toMaxPool.evaluate().isEmpty; i++) {
        await tester.drag(scrollable, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(toRelu, findsOneWidget);
      await tester.tap(find.textContaining('to MaxPool'));
      await tester.pumpAndSettle();
      expect(controller.selectedId, 'main/n3');
    });

    testWidgets('inferred tensors, graph inputs and unknown operators', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      await select(tester, controller, 'main/n1');
      expect(find.textContaining('inferred'), findsWidgets);
      await select(tester, controller, 'main/n4');
      expect(find.text('unknown operator'), findsOneWidget);
      expect(find.text('DOCUMENTATION'), findsNothing);
      expect(find.text('This node has no inputs.'), findsOneWidget);
    });

    testWidgets('IR 1.0 models show nodes without documentation', (
      tester,
    ) async {
      final controller = await pumpModel(tester, version: '1.0', docs: false);
      await select(tester, controller, 'main/n0');
      expect(find.text('DOCUMENTATION'), findsNothing);
      expect(find.text('ai.onnx · opset 17'), findsOneWidget);
      expect(find.text('W'), findsNothing);
    });
  });

  group('search and filters', () {
    test('search matches names, operators and tensor names', () async {
      final controller = ModelViewController(() async => sampleBytes());
      await controller.load();
      List<String> found(String query) {
        controller.search(query);
        return [for (final n in controller.matches) n.id];
      }

      expect(found('relu'), ['main/n1']);
      expect(found('pool'), ['main/n3']);
      // Tensor name `c` links Conv, Relu and MaxPool; `r` links Relu and Add.
      expect(found('w'), contains('main/n0'));
      expect(found('"'), isEmpty);
      controller
        ..search('')
        ..toggleCategory(OperatorCategory.activation);
      expect([for (final n in controller.matches) n.id], ['main/n1']);
      controller.toggleCategory(OperatorCategory.pooling);
      expect(controller.matches, hasLength(2));
      controller.search('w');
      // `w` is only a Conv input, and Conv is outside the chosen families.
      expect(controller.matches, isEmpty);
      controller.clearFilters();
      expect(controller.hasFilter, isFalse);
      expect(controller.matches, hasLength(controller.scene!.nodes.length));
      controller.dispose();
    });

    testWidgets('category chips filter the list and dim the canvas', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      expect(find.byKey(const ValueKey('category-math')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('category-convolution')));
      await tester.pumpAndSettle();
      expect(find.text('1 node(s)'), findsOneWidget);
      expect(controller.focus, {controller.scene!.indexOf('main/n0')});
      await tester.tap(find.byKey(const ValueKey('clear-filters')));
      await tester.pumpAndSettle();
      expect(controller.focus, isNull);
      expect(find.text('8 node(s)'), findsOneWidget);
    });

    testWidgets('search shows an empty state', (tester) async {
      await pumpModel(tester);
      await tester.enterText(
        find.byKey(const ValueKey('node-search')),
        'no-such-thing',
      );
      await tester.pumpAndSettle();
      expect(find.text('0 node(s)'), findsOneWidget);
      expect(
        find.text('No nodes match the current search and filters.'),
        findsOneWidget,
      );
    });
  });

  group('graph controls', () {
    testWidgets('selection highlights upstream and downstream nodes', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      expect(find.text('upstream', findRichText: true), findsNothing);
      await select(tester, controller, 'main/n1');
      expect(find.byKey(const ValueKey('lineage-badge')), findsOneWidget);
      final scene = controller.scene!;
      expect(controller.focus, {
        scene.indexOf('input:0'),
        scene.indexOf('main/n0'),
        scene.indexOf('main/n1'),
        scene.indexOf('main/n2'),
        scene.indexOf('output:0'),
      });
      expect(controller.lineageCounts, (2, 2));
      expect(find.text('2 upstream'), findsOneWidget);
      expect(find.text('2 downstream'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('toggle-lineage')));
      await tester.pumpAndSettle();
      expect(controller.focus, isNull);
      expect(find.byKey(const ValueKey('lineage-badge')), findsNothing);
      expect(find.text('2 upstream'), findsNothing);
    });

    testWidgets('layout direction toggles and keeps the selection', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      controller.select('main/n1');
      expect(controller.scene!.horizontal, isFalse);
      await tester.runAsync(() => controller.setHorizontal(true));
      await tester.pumpAndSettle();
      expect(controller.scene!.horizontal, isTrue);
      expect(controller.selectedId, 'main/n1');
      expect(controller.focus, isNotNull);

      await tester.runAsync(
        () async =>
            tester.tap(find.byKey(const ValueKey('toggle-orientation'))),
      );
      await tester.pumpAndSettle();
      // The button is wired to the controller; give the isolate time to finish.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      expect(controller.scene!.horizontal, isFalse);
    });

    testWidgets('edge labels toggle and the zoom level is shown', (
      tester,
    ) async {
      final controller = await pumpModel(tester);
      expect(controller.showEdgeLabels, isFalse);
      await tester.tap(find.byKey(const ValueKey('toggle-edge-labels')));
      await tester.pump();
      expect(controller.showEdgeLabels, isTrue);

      final zoom = find.byKey(const ValueKey('zoom-level'));
      expect(zoom, findsOneWidget);
      String level() => tester
          .widget<Text>(find.descendant(of: zoom, matching: find.byType(Text)))
          .data!;
      final before = level();
      expect(before, endsWith('%'));
      controller.viewport.zoom(1.5);
      await tester.pump();
      expect(level(), isNot(before));
    });

    testWidgets('arrow keys walk the graph and escape clears', (tester) async {
      final controller = await pumpModel(tester);
      // Focus the canvas by tapping empty space on it.
      await tester.tapAt(const Offset(1100, 900));
      expect(controller.selectedId, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(controller.selectedId, 'input:0');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(controller.selectedId, anyOf('main/n0', 'main/n2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(controller.selectedId, anyOf('input:0', 'main/n1'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.selectedId, isNull);
    });

    test('navigate follows edges and stays put at the ends', () async {
      final controller = ModelViewController(() async => sampleBytes());
      await controller.load();
      controller.select('main/n0');
      controller.navigate(GraphDirection.up);
      expect(controller.selectedId, 'input:0');
      controller.navigate(GraphDirection.up);
      expect(controller.selectedId, 'input:0');
      controller.select('main/n1');
      controller.navigate(GraphDirection.down);
      expect(controller.selectedId, anyOf('main/n2', 'output:0'));
      controller.dispose();
    });

    test('producers and consumers resolve tensor names', () async {
      final controller = ModelViewController(() async => sampleBytes());
      await controller.load();
      expect(controller.producerOf('c'), 'main/n0');
      expect(controller.producerOf('x'), 'input:0');
      expect(controller.producerOf('w'), isNull);
      expect(controller.consumersOf('c'), ['main/n1', 'main/n3']);
      expect(controller.consumersOf('y'), ['output:0']);
      controller.dispose();
    });
  });
}

void viewRestoreTests() {
  group('a saved view', () {
    test(
      'zoom, pan, direction and selection come back after the graph loads',
      () async {
        final first = ModelViewController(() async => sampleBytes());
        await first.load();
        final node = first.scene!.nodes.first.id;
        first.select(node);
        first.viewport.restore(0.4, const Offset(-50, 20), first.scene!);
        final saved = first.snapshot('sig')!;
        expect(saved.selected, node);

        final again = ModelViewController(
          () async => sampleBytes(),
          saved: saved,
        );
        await again.load();
        expect(again.viewport.scale, 0.4);
        expect(again.viewport.offset, const Offset(-50, 20));
        expect(again.selectedId, node);
      },
    );

    test('a node that is no longer there is not selected', () async {
      final c = ModelViewController(
        () async => sampleBytes(),
        saved: const ModelViewSaved(
          scale: 0.5,
          dx: 1,
          dy: 2,
          selected: 'main/does-not-exist',
        ),
      );
      await c.load();
      expect(c.selectedId, isNull);
      expect(c.viewport.scale, 0.5);
    });

    test('the layout direction is the saved one', () async {
      final c = ModelViewController(
        () async => sampleBytes(),
        saved: const ModelViewSaved(scale: 1, dx: 0, dy: 0, horizontal: true),
      );
      await c.load();
      expect(c.horizontal, isTrue);
    });

    test('with nothing saved the graph is fitted as before', () async {
      final c = ModelViewController(() async => sampleBytes());
      await c.load();
      expect(c.viewport.scale, 1, reason: 'fitted when first drawn');
    });
  });
}
