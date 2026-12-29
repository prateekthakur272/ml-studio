import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_browser_controller.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_catalog.dart';
import 'package:ml_studio_desktop/features/models/tensors/tensor_values_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'tensor_fakes.dart';

void main() {
  late FakeTensorSource source;
  late TensorBrowserController controller;

  setUp(() {
    source = FakeTensorSource();
    controller = TensorBrowserController(weightsIr(llm(layers: 12)), source);
  });
  tearDown(() => controller.dispose());

  List<String> names() => [
    for (final i in controller.visible) controller.catalog.tensors[i].name,
  ];

  group('list', () {
    test('keeps file order until asked to sort', () {
      expect(names().first, 'model.embed_tokens.weight');
      expect(names().last, 'lm_head.weight');
      controller.toggleDirection();
      expect(names().first, 'lm_head.weight');
    });

    test('searches every word and filters dtype, rank and size', () {
      controller.search('layers.11 q_proj');
      expect(names(), ['model.layers.11.self_attn.q_proj.weight']);
      controller.clearFilters();
      controller.filterDtype('bfloat16');
      expect(names(), hasLength(12 * 7));
      controller.filterRank(1);
      expect(names(), isEmpty);
      controller.filterDtype(null);
      expect(names(), hasLength(12 * 2 + 1));
      controller.filterRank(null);
      controller.filterSize(SizeFilter.mib);
      // The embedding, the head and three MLP matrices per layer.
      expect(names(), hasLength(2 + 12 * 3));
      controller.filterSize(SizeFilter.hundredMib);
      expect(names(), isEmpty);
    });

    test('sorts names naturally and quantities largest first', () {
      controller.sortBy(TensorSort.name);
      controller.search('q_proj');
      expect(names().take(3).map((n) => n.split('.')[2]), ['0', '1', '2']);
      expect(names().last, contains('.11.'));
      controller.clearFilters();
      controller.sortBy(TensorSort.size);
      expect(names().take(2), ['model.embed_tokens.weight', 'lm_head.weight']);
      controller.sortBy(TensorSort.parameters);
      expect(names().last, contains('norm'));
    });

    test('totals and the dtype breakdown', () {
      final catalog = controller.catalog;
      expect(catalog.tensors, hasLength(12 * 9 + 3));
      expect(catalog.dtypeCounts.first.key, 'bfloat16');
      expect(catalog.dtypeCounts.first.value, 12 * 7);
      expect(catalog.ranks, [1, 2]);
      expect(catalog.totalParameters, greaterThan(32000 * 512 * 2));
    });
  });

  group('grouping', () {
    GroupRow group(String path) =>
        controller.rows.whereType<GroupRow>().firstWhere((r) => r.path == path);

    test('files tensors by prefix, joining single chains', () {
      controller.setGrouped(true);
      expect(
        controller.rows.whereType<GroupRow>().map((r) => r.path),
        containsAll(['model', 'model.layers']),
      );
      expect(group('model').count, 12 * 9 + 2);
      expect(group('model.layers').expanded, isFalse);
      // A folder with a single tensor is shown as that tensor.
      expect(
        controller.rows.whereType<TensorRow>().map((r) => r.label),
        containsAll(['embed_tokens.weight', 'norm.weight', 'lm_head.weight']),
      );
      controller.toggleGroup('model.layers');
      expect(group('model.layers.0').count, 9);
      controller.toggleGroup('model.layers.0');
      controller.toggleGroup('model.layers.0.mlp');
      final leaf = controller.rows.whereType<TensorRow>().firstWhere(
        (r) => r.label == 'gate_proj.weight',
      );
      expect(leaf.depth, 4);
      controller.toggleGroup('model');
      expect(controller.rows, hasLength(2));
    });

    test('expands and collapses everything', () {
      controller.setGrouped(true);
      controller.expandAll(true);
      expect(controller.rows.whereType<TensorRow>(), hasLength(12 * 9 + 3));
      controller.expandAll(false);
      expect(controller.rows.map((r) => r.depth).toSet(), {0});
    });

    test('a search with few matches opens its groups', () {
      controller.setGrouped(true);
      controller.search('layers.7.mlp');
      expect(controller.rows.whereType<TensorRow>(), hasLength(3));
      // The chain above them is one line.
      expect(
        controller.rows.whereType<GroupRow>().single.label,
        'model.layers.7.mlp',
      );
      controller.toggleGroup('model.layers.7.mlp');
      expect(controller.rows.whereType<TensorRow>(), isEmpty);
    });
  });

  group('statistics', () {
    test('runs once and keeps the result', () async {
      await controller.computeStats('lm_head.weight');
      await controller.computeStats('lm_head.weight');
      expect(source.statsRequests, hasLength(1));
      expect(controller.statsOf('lm_head.weight'), isA<StatsDone>());
    });

    test('cancel stops the call and can be retried', () async {
      source.holdStats = true;
      final running = controller.computeStats('lm_head.weight');
      expect(controller.statsOf('lm_head.weight'), isA<StatsRunning>());
      controller.cancelStats('lm_head.weight');
      expect(controller.statsOf('lm_head.weight'), isA<StatsCancelled>());
      await running;
      expect(source.cancelled, 1);
      source.holdStats = false;
      await controller.computeStats('lm_head.weight');
      expect(controller.statsOf('lm_head.weight'), isA<StatsDone>());
    });

    test('selecting another tensor cancels the running one', () async {
      source.holdStats = true;
      controller.select(0);
      final running = controller.computeStats(controller.selectedTensor!.name);
      controller.select(1);
      await running;
      expect(source.cancelled, 1);
      expect(
        controller.statsOf('model.embed_tokens.weight'),
        isA<StatsCancelled>(),
      );
    });

    test('a failure keeps its message', () async {
      source.statsError = workerError(
        ErrorCode.invalidRequest,
        'values for q2_k are not supported',
      );
      await controller.computeStats('lm_head.weight');
      final state = controller.statsOf('lm_head.weight') as StatsFailed;
      expect(state.error.message, contains('q2_k'));
    });

    test('disposing cancels what is running', () async {
      source.holdStats = true;
      final other = TensorBrowserController(weightsIr(llm(layers: 1)), source);
      final running = other.computeStats('lm_head.weight');
      other.dispose();
      await running;
      expect(source.cancelled, 1);
    });
  });

  group('values', () {
    TensorValuesController view(List<int> shape) =>
        TensorValuesController(source, 't', shape);

    test('starts with a bounded window of the last two dimensions', () {
      expect(view([3, 1000, 2000]).lengths, [1, 32, 16]);
      expect(view([5]).lengths, [5]);
      expect(view([100000]).lengths, [256]);
      expect(view([]).lengths, isEmpty);
    });

    test('validates before asking the worker', () async {
      final c = view([100, 200]);
      await c.request([0, 0], [100, 200]);
      expect(c.problem, contains('At most 4,096'));
      await c.request([100, 0], [1, 1]);
      expect(c.problem, contains('start must be between 0 and 99'));
      await c.request([90, 0], [20, 1]);
      expect(c.problem, contains('only 10 values'));
      await c.request([0, 0], [0, 1]);
      expect(c.problem, contains('at least 1'));
      await c.request([null, 0], [1, 1]);
      expect(c.problem, contains('whole numbers'));
      expect(source.requests, isEmpty);
      // A huge length must not overflow past the limit.
      final huge = view([1 << 62, 1 << 62]);
      await huge.request([0, 0], [1 << 62, 1 << 62]);
      expect(huge.problem, contains('At most'));
      expect(source.requests, isEmpty);
    });

    test('pages through rows and columns without leaving the tensor', () async {
      final c = view([70, 40]);
      await c.load();
      expect(source.requests.last.$2, [0, 0]);
      expect(source.requests.last.$3, [32, 16]);
      expect(c.tableColumns, 16);
      await c.page(0, 1);
      await c.page(0, 1);
      expect(c.starts, [64, 0]);
      expect(c.lengths, [6, 16]);
      expect(c.canPage(0, 1), isFalse);
      await c.page(0, -1);
      expect(c.starts, [32, 0]);
      expect(c.lengths, [32, 16]);
      await c.page(1, 1);
      expect(c.starts, [32, 16]);
    });

    test('a late answer never replaces a newer one', () async {
      source.holdSlices = true;
      final c = view([1000]);
      final first = c.request([0], [2]);
      final second = c.request([10], [2]);
      source.slices[1].complete();
      await second;
      source.slices[0].complete();
      await first;
      expect(c.shownStarts, [10]);
      expect(c.slice!.values.first, 2.5);
      expect(c.loading, isFalse);
    });

    test('indexes and copies what is shown', () async {
      final c = view([2, 3, 4]);
      await c.load();
      expect(c.lengths, [1, 3, 4]);
      expect(c.tableColumns, 4);
      expect(c.copyText().split('\n'), hasLength(3));
      await c.request([0, 0, 0], [2, 3, 4]);
      expect(c.tableColumns, isNull);
      expect(c.indexOf(23), [1, 2, 3]);
      expect(c.copyText().split('\n'), hasLength(24));
      final matrix = view([2, 2]);
      await matrix.load();
      expect(matrix.copyText(), '0.0\t0.25\n0.5\t0.75');
    });

    test('a wide window is a list, and empty tensors are never read', () async {
      final wide = view([1, 4000]);
      await wide.request([0, 0], [1, 1000]);
      expect(wide.tableColumns, isNull);
      final empty = view([0, 4]);
      await empty.load();
      expect(empty.problem, contains('no elements'));
      expect(source.requests, hasLength(1));
    });
  });
}
