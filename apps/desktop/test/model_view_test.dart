import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/model_view.dart';
import 'package:ml_studio_desktop/features/models/model_view_controller.dart';
import 'package:ml_studio_desktop/features/models/node_inspector.dart';

final _ir = {
  'schema_version': '1.0',
  'model': {
    'name': 'm',
    'source_format': 'onnx',
    'framework': null,
    'framework_version': null,
    'support_level': 'partial',
    'warnings': ['something is not supported'],
    'opsets': {'ai.onnx': 17},
    'graphs': [
      {
        'id': 'main',
        'name': 'g',
        'parent_node': null,
        'inputs': [
          {
            'name': 'x',
            'shape': ['batch', null],
            'dtype': 'float32',
            'source_dtype': 'FLOAT',
            'provenance': 'declared',
          },
        ],
        'outputs': <Object>[],
        'initializers': <Object>[],
        'values': <Object>[],
        'edges': <Object>[],
        'nodes': [
          {
            'id': 'main/n0',
            'source_id': null,
            'name': 'Relu (unnamed)',
            'domain': 'ai.onnx',
            'operator': 'Relu',
            'inputs': ['x'],
            'outputs': ['y'],
            'attributes': <Object>[],
            'support_level': 'full',
          },
        ],
      },
    ],
  },
};

void main() {
  testWidgets('shows warnings and the selected node', (tester) async {
    tester.view.physicalSize = const Size(1200, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ModelViewController(
      () async => utf8.encode(jsonEncode(_ir)),
    );
    // Parsing and layout use real isolates.
    await tester.runAsync(controller.load);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => Row(
              children: [
                Expanded(child: ModelView(controller: controller)),
                SizedBox(
                  width: 300,
                  child: NodeInspector(controller: controller),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 warning(s)'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('node-search')), 'relu');
    await tester.pumpAndSettle();
    expect(find.text('1 node(s)'), findsOneWidget);
    // The node list comes first; the inspector also names the operator.
    await tester.tap(find.text('Relu').first);
    await tester.pumpAndSettle();
    expect(find.text('unnamed in the file'), findsOneWidget);
    expect(
      find.text('float32 · [batch, ?] · declared · dynamic'),
      findsOneWidget,
    );
    expect(find.text('no metadata (unknown)'), findsOneWidget);
  });
}
