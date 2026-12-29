import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'tensor_catalog.dart';
import 'tensor_data_source.dart';
import 'tensor_values_controller.dart';

/// Where a tensor's statistics calculation stands.
sealed class StatsState {
  const StatsState();
}

class StatsRunning extends StatsState {
  StatsRunning();
  final cancel = Completer<void>();
}

class StatsDone extends StatsState {
  const StatsDone(this.result);
  final TensorStatsResult result;
}

class StatsFailed extends StatsState {
  const StatsFailed(this.error);
  final AppError error;
}

class StatsCancelled extends StatsState {
  const StatsCancelled();
}

enum BrowserTab { tensors, details, warnings }

/// How many tensors keep their loaded value window.
const _keptViews = 8;

/// The state of the Tensor Browser of one weights-only model.
class TensorBrowserController extends ChangeNotifier {
  TensorBrowserController(this.ir, this.source)
    : catalog = TensorCatalog(ir.graphs.first.initializers) {
    _refresh();
  }

  final ModelIr ir;
  final TensorDataSource source;
  final TensorCatalog catalog;

  BrowserTab tab = BrowserTab.tensors;
  TensorFilter filter = const TensorFilter();
  TensorSort sort = TensorSort.file;
  bool ascending = true;
  bool grouped = false;

  /// Indices into the catalog that pass the filter, in order.
  List<int> visible = const [];

  /// The lines of the grouped view; empty in the flat view.
  List<BrowserRow> rows = const [];

  int? selected;

  GroupedTensors? _groups;
  final _expanded = <String>{};
  bool _expansionChosen = false;

  /// While searching with few matches, groups are open unless closed here.
  final _closedInSearch = <String>{};

  final _stats = <String, StatsState>{};
  final _views = <String, TensorValuesController>{};
  bool _disposed = false;

  TensorInfo? get selectedTensor =>
      selected == null ? null : catalog.tensors[selected!];

  bool get _openAll => filter.query.trim().isNotEmpty && visible.length <= 500;

  void _refresh() {
    visible = catalog.visible(filter, sort, ascending);
    _groups = null;
    _closedInSearch.clear();
    _layout();
  }

  void _layout() {
    if (!grouped) {
      rows = const [];
      return;
    }
    final groups = _groups ??= catalog.group(visible, sort, ascending);
    if (!_expansionChosen) {
      // Open the outer level when that is a short list.
      final top = groups.topPaths;
      if (top.length <= 20) _expanded.addAll(top);
      _expansionChosen = true;
    }
    rows = groups.rows(
      _openAll ? (p) => !_closedInSearch.contains(p) : _expanded.contains,
    );
  }

  void _setFilter(TensorFilter next) {
    filter = next;
    _refresh();
    _notify();
  }

  void search(String query) => _setFilter(
    TensorFilter(
      query: query,
      dtype: filter.dtype,
      rank: filter.rank,
      size: filter.size,
    ),
  );

  void filterDtype(String? dtype) => _setFilter(
    TensorFilter(
      query: filter.query,
      dtype: dtype,
      rank: filter.rank,
      size: filter.size,
    ),
  );

  void filterRank(int? rank) => _setFilter(
    TensorFilter(
      query: filter.query,
      dtype: filter.dtype,
      rank: rank,
      size: filter.size,
    ),
  );

  void filterSize(SizeFilter size) => _setFilter(
    TensorFilter(
      query: filter.query,
      dtype: filter.dtype,
      rank: filter.rank,
      size: size,
    ),
  );

  void clearFilters() => _setFilter(const TensorFilter());

  /// Quantities start with the largest first; names and file order ascending.
  void sortBy(TensorSort next) {
    if (next == sort) return;
    sort = next;
    ascending = next == TensorSort.file || next == TensorSort.name;
    _refresh();
    _notify();
  }

  void toggleDirection() {
    ascending = !ascending;
    _refresh();
    _notify();
  }

  void setGrouped(bool value) {
    if (grouped == value) return;
    grouped = value;
    _layout();
    _notify();
  }

  void toggleGroup(String path) {
    final set = _openAll ? _closedInSearch : _expanded;
    if (!set.remove(path)) set.add(path);
    _layout();
    _notify();
  }

  void expandAll(bool expand) {
    final paths = _groups?.paths ?? const <String>[];
    _expanded.clear();
    _closedInSearch.clear();
    (expand ? _expanded : _closedInSearch).addAll(paths);
    _layout();
    _notify();
  }

  void showTab(BrowserTab next) {
    tab = next;
    _notify();
  }

  /// Selecting another tensor stops the calculation for the previous one.
  void select(int? index) {
    if (index == selected) return;
    final previous = selectedTensor?.name;
    if (previous != null) cancelStats(previous);
    selected = index;
    _notify();
  }

  StatsState? statsOf(String name) => _stats[name];

  Future<void> computeStats(String name) async {
    if (_stats[name] is StatsRunning || _stats[name] is StatsDone) return;
    final running = StatsRunning();
    _stats[name] = running;
    _notify();
    StatsState next;
    try {
      next = StatsDone(
        await source.stats(name, cancelWhen: running.cancel.future),
      );
    } on AppError catch (error) {
      next = error.code == ErrorCode.taskCancelled
          ? const StatsCancelled()
          : StatsFailed(error);
    } catch (error) {
      next = StatsFailed(
        AppError(
          ErrorCode.internalError,
          'The statistics could not be computed.',
          component: 'tensors',
          details: '${error.runtimeType}',
        ),
      );
    }
    // Cancelled or restarted meanwhile: this answer is stale.
    if (_disposed || !identical(_stats[name], running)) return;
    _stats[name] = next;
    _notify();
  }

  void cancelStats(String name) {
    final state = _stats[name];
    if (state is! StatsRunning) return;
    if (!state.cancel.isCompleted) state.cancel.complete();
    _stats[name] = const StatsCancelled();
    _notify();
  }

  /// The value viewer of a tensor, or null when its shape is not fixed.
  TensorValuesController? valuesOf(TensorInfo tensor) {
    final shape = tensor.shape;
    if (shape == null || shape.any((d) => d is! int)) return null;
    final existing = _views.remove(tensor.name);
    final view =
        existing ??
        TensorValuesController(source, tensor.name, shape.cast<int>());
    // Re-inserted last: the map is ordered by use.
    _views[tensor.name] = view;
    while (_views.length > _keptViews) {
      final oldest = _views.keys.first;
      final dropped = _views.remove(oldest)!;
      // The widget showing it may still be in the tree for this frame.
      scheduleMicrotask(dropped.dispose);
    }
    return view;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final state in _stats.values) {
      if (state is StatsRunning && !state.cancel.isCompleted) {
        state.cancel.complete();
      }
    }
    for (final view in _views.values) {
      view.dispose();
    }
    super.dispose();
  }
}
