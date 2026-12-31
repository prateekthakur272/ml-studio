import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/model_view_controller.dart';
import 'package:ml_studio_desktop/features/models/node_inspector.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'model_fixture.dart';
import 'support.dart';
import 'tensor_fakes.dart';

void main() {
  late FakeTensorSource source;
  late FakeServices fake;

  Future<TensorBrowserController> pumpBrowser(
    WidgetTester tester, {
    String format = 'pytorch',
    List<String> warnings = const [],
    Map<String, Object?>? details,
    Size size = const Size(1100, 800),
    String? reason = 'PyTorch checkpoint files cannot be run here yet',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    source = FakeTensorSource();
    fake = FakeServices();
    final controller = TensorBrowserController(
      weightsIr(
        llm(layers: 3),
        format: format,
        warnings: warnings,
        details: details,
      ),
      source,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(
        fake,
        TensorBrowser(controller: controller, playgroundReason: reason),
      ),
    );
    return controller;
  }

  Finder row(String name) => find.byKey(ValueKey('tensor-$name'));
  const q = 'model.layers.0.self_attn.q_proj.weight';

  testWidgets('says that a weights file is not a model structure', (
    tester,
  ) async {
    await pumpBrowser(tester);
    expect(find.byKey(const ValueKey('weights-banner')), findsOneWidget);
    expect(
      find.text("This file holds weights, not the model's structure"),
      findsOneWidget,
    );
    expect(find.textContaining('Python code that is not in'), findsOneWidget);
    expect(find.text('30 tensors'), findsOneWidget);
    expect(find.text('PyTorch checkpoint'), findsOneWidget);
    expect(find.textContaining('bfloat16 × 21'), findsOneWidget);
    expect(
      find.byTooltip('PyTorch checkpoint files cannot be run here yet'),
      findsOneWidget,
    );
  });

  testWidgets('search and filters narrow the list', (tester) async {
    await pumpBrowser(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tensor-search')),
      'q_proj',
    );
    await tester.pump();
    expect(find.text('3 of 30 tensors'), findsOneWidget);
    expect(row(q), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('tensor-search')),
      'nothing',
    );
    await tester.pump();
    expect(find.textContaining('No tensors match'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(find.text('30 tensors'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('filter-dtype')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('float32').last);
    await tester.pumpAndSettle();
    expect(find.text('9 of 30 tensors'), findsOneWidget);
  });

  testWidgets('groups expand and collapse', (tester) async {
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const ValueKey('view-grouped')));
    await tester.pump();
    expect(find.byKey(const ValueKey('group-model.layers')), findsOneWidget);
    expect(row(q), findsNothing);
    await tester.tap(find.byKey(const ValueKey('group-model.layers')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('group-model.layers.0')));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('group-model.layers.0.self_attn')),
    );
    await tester.pump();
    expect(row(q), findsOneWidget);
    await tester.tap(find.byTooltip('Collapse all groups'));
    await tester.pump();
    expect(row(q), findsNothing);
  });

  testWidgets('the detail panel shows metadata and computes statistics', (
    tester,
  ) async {
    final controller = await pumpBrowser(tester);
    await tester.tap(row(q));
    await tester.pump();
    expect(find.text('STATISTICS'), findsOneWidget);
    expect(find.text('[512, 512]'), findsOneWidget);
    expect(find.text('BFLOAT16'), findsOneWidget);
    expect(source.statsRequests, isEmpty);

    source.holdStats = true;
    await tester.tap(find.byKey(const ValueKey('compute-stats')));
    await tester.pump();
    expect(find.byKey(const ValueKey('stats-running')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cancel-stats')));
    await tester.pump();
    expect(find.text('Calculation cancelled.'), findsOneWidget);
    expect(source.cancelled, 1);

    source.holdStats = false;
    await tester.tap(find.byKey(const ValueKey('compute-stats')));
    await tester.pumpAndSettle();
    expect(find.text('EXACT'), findsOneWidget);
    expect(find.textContaining('zeros 3'), findsOneWidget);

    source.exactStats = false;
    controller.select(2);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('compute-stats')));
    await tester.pumpAndSettle();
    expect(find.text('PARTIAL'), findsOneWidget);
    expect(find.textContaining('1,024 analysed'), findsOneWidget);
  });

  testWidgets('a statistics failure shows the message and can retry', (
    tester,
  ) async {
    await pumpBrowser(tester);
    source.statsError = workerError(
      ErrorCode.invalidRequest,
      'values for q2_k are not supported',
    );
    await tester.tap(row(q));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('compute-stats')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('values for q2_k are not supported (ref '),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('values are read on request, paged, checked and copied', (
    tester,
  ) async {
    await pumpBrowser(tester, size: const Size(1200, 1100));
    await tester.tap(row(q));
    await tester.pump();
    expect(source.requests, isEmpty);
    await tester.tap(find.byKey(const ValueKey('load-values')));
    await tester.pumpAndSettle();
    expect(source.requests.single.$2, [0, 0]);
    expect(source.requests.single.$3, [32, 16]);
    expect(find.byKey(const ValueKey('values-table')), findsOneWidget);
    expect(find.text('0.25'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('page-next-0')));
    await tester.pumpAndSettle();
    expect(source.requests.last.$2, [32, 0]);
    expect(find.textContaining('Rows 32–63'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('slice-length-0')), '512');
    await tester.enterText(find.byKey(const ValueKey('slice-length-1')), '512');
    await tester.ensureVisible(find.byKey(const ValueKey('load-values')));
    await tester.tap(find.byKey(const ValueKey('load-values')));
    await tester.pump();
    expect(find.textContaining('At most 4,096 values'), findsNothing);
    expect(find.textContaining('only 480 values from 32'), findsOneWidget);
    expect(source.requests, hasLength(2));

    await tester.ensureVisible(find.byKey(const ValueKey('copy-values')));
    await tester.tap(find.byKey(const ValueKey('copy-values')));
    await tester.pump();
    expect(fake.copied.single.split('\n'), hasLength(32));
  });

  testWidgets('a refused read is shown in words', (tester) async {
    await pumpBrowser(tester, size: const Size(1200, 1100));
    source.sliceError = workerError(
      ErrorCode.unsupportedFormat,
      'This worker cannot read PyTorch checkpoint files.',
    );
    await tester.tap(row(q));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('load-values')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This worker cannot read PyTorch'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('values-table')), findsNothing);
  });

  testWidgets('format details are searchable and warnings listed', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      format: 'gguf',
      warnings: ['Two tensors could not be read.'],
      details: {
        'version': 3,
        'metadata': {
          'general.architecture': 'llama',
          'tokenizer.ggml.tokens': {'type': 'string', 'length': 32000},
        },
        'quantization_summary': {'q4_k': 20},
      },
    );
    expect(find.text('Quantized: q4_k × 20'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('browser-tab-details')));
    await tester.pump();
    expect(find.text('general.architecture'), findsOneWidget);
    expect(find.text('array of string, 32,000 items'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('detail-search')), 'arch');
    await tester.pump();
    expect(find.text('llama'), findsOneWidget);
    expect(find.text('tokenizer.ggml.tokens'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('browser-tab-warnings')));
    await tester.pump();
    expect(find.text('Two tensors could not be read.'), findsOneWidget);
  });

  testWidgets('a narrow window swaps the list for the details', (tester) async {
    await pumpBrowser(tester, size: const Size(480, 800));
    await tester.tap(row(q));
    await tester.pump();
    expect(find.byKey(const ValueKey('tensor-search')), findsNothing);
    await tester.tap(find.byTooltip('Close tensor details'));
    await tester.pump();
    expect(find.byKey(const ValueKey('tensor-search')), findsOneWidget);
  });

  testWidgets('ONNX initializers offer the same values viewer', (tester) async {
    tester.view.physicalSize = const Size(1200, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = FakeTensorSource();
    final controller = ModelViewController(
      () async => utf8.encode(jsonEncode(sampleIr())),
    )..tensorSource = source;
    addTearDown(controller.dispose);
    await tester.runAsync(controller.load);
    controller.select('main/n0');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NodeInspector(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('view-values-w')));
    await tester.tap(find.byKey(const ValueKey('view-values-w')));
    await tester.pumpAndSettle();
    expect(find.text('Values of w'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('load-values')));
    await tester.pumpAndSettle();
    expect(source.requests.single.$1, 'w');
    expect(source.requests.single.$3, [1, 1, 3, 3]);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Values of w'), findsNothing);
    // Inputs are not stored, so they have no action.
    expect(find.byKey(const ValueKey('view-values-x')), findsNothing);
  });
}
