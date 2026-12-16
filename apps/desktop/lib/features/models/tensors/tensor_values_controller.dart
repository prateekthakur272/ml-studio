import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../inspector_widgets.dart' show formatCount;
import 'tensor_data_source.dart';

/// Rows and columns asked for when a tensor is first shown.
/// A wider window is listed value by value instead of laid out as a table.
const maxTableColumns = 256;

const _defaultRows = 32;
const _defaultColumns = 16;
const _defaultRun = 256;

/// One window of one tensor's values. Requests are validated here first, so
/// more than [maxSliceElements] values are never asked for.
class TensorValuesController extends ChangeNotifier {
  TensorValuesController(this.source, this.tensorName, List<int> shape)
    : shape = List.unmodifiable(shape),
      starts = List.filled(shape.length, 0),
      lengths = _defaultLengths(shape);

  final TensorDataSource source;
  final String tensorName;
  final List<int> shape;

  /// The window being edited; [shownStarts] is what [slice] holds.
  List<int> starts;
  List<int> lengths;
  List<int> shownStarts = const [];
  List<int> shownLengths = const [];

  TensorSlice? slice;
  bool loading = false;

  /// What is wrong with the window the user typed.
  String? problem;
  AppError? error;

  int _generation = 0;
  bool _disposed = false;

  int get rank => shape.length;

  bool get isEmptyTensor => shape.contains(0);

  static List<int> _defaultLengths(List<int> shape) {
    final result = List.filled(shape.length, 1);
    if (shape.length == 1) {
      result[0] = shape[0].clamp(1, _defaultRun);
    } else if (shape.length > 1) {
      final last = shape.length - 1;
      result[last] = shape[last].clamp(1, _defaultColumns);
      result[last - 1] = shape[last - 1].clamp(1, _defaultRows);
    }
    return result;
  }

  /// Why this window cannot be requested, or null when it can.
  String? validate(List<int?> starts, List<int?> lengths) {
    if (isEmptyTensor) return 'This tensor has no elements.';
    var count = 1;
    for (var i = 0; i < rank; i++) {
      final start = starts[i];
      final length = lengths[i];
      if (start == null || length == null) {
        return 'Dimension $i: enter whole numbers.';
      }
      if (start < 0 || start >= shape[i]) {
        return 'Dimension $i: start must be between 0 and '
            '${formatCount(shape[i] - 1)}.';
      }
      if (length < 1) return 'Dimension $i: length must be at least 1.';
      if (length > shape[i] - start) {
        return 'Dimension $i: only ${formatCount(shape[i] - start)} values '
            'from $start.';
      }
      // Checked inside the loop so the product cannot overflow.
      if (length > maxSliceElements) count = maxSliceElements + 1;
      if (count <= maxSliceElements) count *= length;
    }
    if (count > maxSliceElements) {
      return 'At most ${formatCount(maxSliceElements)} values can be read at '
          'once. Make a length smaller.';
    }
    return null;
  }

  /// Loads the window the user typed; null entries are not numbers.
  Future<void> request(List<int?> nextStarts, List<int?> nextLengths) async {
    problem = validate(nextStarts, nextLengths);
    if (problem != null) {
      _notify();
      return;
    }
    starts = nextStarts.cast<int>().toList();
    lengths = nextLengths.cast<int>().toList();
    _pageSizes.clear();
    await load();
  }

  Future<void> load() async {
    problem = validate(starts, lengths);
    if (problem != null) {
      _notify();
      return;
    }
    final generation = ++_generation;
    final requestedStarts = List.of(starts);
    final requestedLengths = List.of(lengths);
    loading = true;
    error = null;
    _notify();
    TensorSlice? result;
    AppError? failure;
    try {
      result = await source.readSlice(
        tensorName,
        starts: requestedStarts,
        lengths: requestedLengths,
      );
    } on AppError catch (e) {
      failure = e;
    } catch (e) {
      failure = AppError(
        ErrorCode.internalError,
        'The values could not be read.',
        component: 'tensors',
        details: '${e.runtimeType}',
      );
    }
    // A newer request has replaced this one.
    if (generation != _generation || _disposed) return;
    loading = false;
    error = failure;
    slice = result;
    shownStarts = result == null ? const [] : requestedStarts;
    shownLengths = result == null ? const [] : requestedLengths;
    _notify();
  }

  /// Whether a page before ([direction] -1) or after (1) exists along [dim].
  bool canPage(int dim, int direction) =>
      direction < 0 ? starts[dim] > 0 : starts[dim] + lengths[dim] < shape[dim];

  Future<void> page(int dim, int direction) async {
    if (!canPage(dim, direction)) return;
    // The last page may be short, so the full page size is remembered.
    final size = _pageSizes[dim] ??= lengths[dim];
    final start = (starts[dim] + direction * size).clamp(0, shape[dim] - 1);
    starts = List.of(starts)..[dim] = start;
    lengths = List.of(lengths)..[dim] = size.clamp(1, shape[dim] - start);
    await load();
  }

  final _pageSizes = <int, int>{};

  /// The shown window as text: tab separated for a table, else one per line.
  String copyText() {
    final values = slice?.values ?? const [];
    final columns = tableColumns;
    if (columns == null) return values.map(formatValue).join('\n');
    return [
      for (var row = 0; row < values.length; row += columns)
        values.skip(row).take(columns).map(formatValue).join('\t'),
    ].join('\n');
  }

  /// The column count when the shown window is a matrix: two or more
  /// dimensions where only the last two are longer than one.
  int? get tableColumns {
    final data = slice;
    if (data == null || shownLengths.length < 2) return null;
    final outer = shownLengths.take(shownLengths.length - 2);
    final columns = shownLengths.last;
    final rows = shownLengths[shownLengths.length - 2];
    if (columns > maxTableColumns ||
        outer.any((l) => l != 1) ||
        data.values.length != rows * columns) {
      return null;
    }
    return columns;
  }

  /// Tensor index of the [flat]th shown value, in row-major order.
  List<int> indexOf(int flat) {
    final index = List.filled(shownLengths.length, 0);
    var rest = flat;
    for (var i = shownLengths.length - 1; i >= 0; i--) {
      index[i] = shownStarts[i] + rest % shownLengths[i];
      rest ~/= shownLengths[i];
    }
    return index;
  }

  static String formatValue(Object? value) {
    if (value is double) {
      if (value.isNaN) return 'nan';
      if (value.isInfinite) return value > 0 ? 'inf' : '-inf';
    }
    return '$value';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
