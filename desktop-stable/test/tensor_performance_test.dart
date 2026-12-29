import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser_controller.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_catalog.dart';

import 'tensor_fakes.dart';

/// 200,000 tensors, the most the contract lists.
void main() {
  testWidgets('200,000 tensors: only visible rows are built and filtering '
      'stays under a second', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ir = weightsIr([
      for (var i = 0; i < 200000; i++)
        tensorRecord('model.layers.${i ~/ 9}.block.p${i % 9}.weight', [
          16,
          1 + i % 7,
        ]),
    ]);
    final controller = TensorBrowserController(ir, FakeTensorSource());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TensorBrowser(controller: controller)),
      ),
    );
    final rows = find.byWidgetPredicate(
      (w) => switch (w.key) {
        ValueKey<String>(:final value) =>
          value.startsWith('tensor-model.') || value.startsWith('group-'),
        _ => false,
      },
    );
    expect(rows.evaluate().length, inInclusiveRange(5, 60));

    final times = <String, int>{};
    void timed(String name, void Function() action) {
      final watch = Stopwatch()..start();
      action();
      times[name] = watch.elapsedMilliseconds;
    }

    timed('first search', () => controller.search('layers.12345'));
    expect(controller.visible, isNotEmpty);
    timed('second search', () => controller.search('p3'));
    timed('clear', controller.clearFilters);
    timed('rank filter', () => controller.filterRank(2));
    timed('sort by size', () => controller.sortBy(TensorSort.size));
    timed('sort by name', () => controller.sortBy(TensorSort.name));
    timed('search sorted', () => controller.search('p3'));
    controller.clearFilters();
    timed('group', () => controller.setGrouped(true));
    timed('toggle group', () => controller.toggleGroup('model.layers'));
    controller.toggleGroup('model.layers');
    debugPrint('200k timings (ms): $times');
    for (final MapEntry(:key, :value) in times.entries) {
      if (key.contains('search') || key == 'rank filter' || key == 'clear') {
        expect(value, lessThan(1000), reason: key);
      }
      // The one-off preparations are allowed more on a slow machine.
      expect(value, lessThan(4000), reason: key);
    }
    await tester.pump();
    expect(rows.evaluate().length, inInclusiveRange(5, 60));
  });
}
