import 'package:ml_studio_domain/ml_studio_domain.dart';

enum TensorSort {
  file('File order'),
  name('Name'),
  size('Stored size'),
  parameters('Parameters');

  const TensorSort(this.label);
  final String label;
}

/// Stored size ranges offered by the size filter.
enum SizeFilter {
  any('Any size', 0, null),
  small('Under 1 MiB', 0, 1 << 20),
  mib('1 MiB and more', 1 << 20, null),
  tenMib('10 MiB and more', 10 << 20, null),
  hundredMib('100 MiB and more', 100 << 20, null);

  const SizeFilter(this.label, this.min, this.below);
  final String label;
  final int min;
  final int? below;

  bool accepts(int bytes) => bytes >= min && (below == null || bytes < below!);
}

class TensorFilter {
  const TensorFilter({
    this.query = '',
    this.dtype,
    this.rank,
    this.size = SizeFilter.any,
  });

  final String query;
  final String? dtype;

  /// [maxRankChoice] means that rank or higher.
  final int? rank;
  final SizeFilter size;

  static const maxRankChoice = 5;

  bool get isActive =>
      query.trim().isNotEmpty ||
      dtype != null ||
      rank != null ||
      size != SizeFilter.any;
}

/// One visible line of the grouped view.
sealed class BrowserRow {
  const BrowserRow(this.depth);
  final int depth;
}

class GroupRow extends BrowserRow {
  const GroupRow(
    super.depth, {
    required this.path,
    required this.label,
    required this.count,
    required this.parameters,
    required this.bytes,
    required this.expanded,
  });

  /// The full dotted prefix, unique among groups.
  final String path;
  final String label;
  final int count;
  final int parameters;
  final int bytes;
  final bool expanded;
}

class TensorRow extends BrowserRow {
  const TensorRow(super.depth, this.index, this.label);

  /// Position in [TensorCatalog.tensors].
  final int index;
  final String label;
}

class _Group {
  _Group(this.path, this.label);

  String path;
  String label;

  /// Groups and tensor indices, in the order they first appear.
  final children = <Object>[];
  final groups = <String, _Group>{};
  int count = 0;
  int parameters = 0;
  int bytes = 0;
}

/// A tensor list prepared for searching, sorting and grouping. Everything
/// expensive is computed once and cached: filtering 200,000 entries is one
/// pass over prepared keys.
class TensorCatalog {
  TensorCatalog(this.tensors)
    : elements = [for (final t in tensors) t.elementCount ?? 0],
      bytes = [for (final t in tensors) t.byteSize ?? 0];

  final List<TensorInfo> tensors;
  final List<int> elements;
  final List<int> bytes;

  late final int totalParameters = elements.fold(0, (a, b) => a + b);
  late final int totalBytes = bytes.fold(0, (a, b) => a + b);

  late final int quantizedCount = tensors
      .where((t) => t.quantization != null)
      .length;

  /// Tensor count per dtype, most frequent first.
  late final List<MapEntry<String, int>> dtypeCounts = () {
    final counts = <String, int>{};
    for (final t in tensors) {
      counts[t.dtype] = (counts[t.dtype] ?? 0) + 1;
    }
    return counts.entries.toList()..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  }();

  late final List<int> ranks = {
    for (final t in tensors)
      (t.shape?.length ?? 0).clamp(0, TensorFilter.maxRankChoice),
  }.toList()..sort();

  late final List<String> _lower = [
    for (final t in tensors) t.name.toLowerCase(),
  ];

  static final _digits = RegExp(r'\d+');

  /// Digit runs padded, so `layers.2` sorts before `layers.10`.
  late final List<String> _naturalKeys = [
    for (final name in _lower)
      name.replaceAllMapped(_digits, (m) => m[0]!.padLeft(10, '0')),
  ];

  final _orders = <(TensorSort, bool), List<int>>{};

  List<int> _order(TensorSort sort, bool ascending) =>
      _orders[(sort, ascending)] ??= () {
        final order = List.generate(tensors.length, (i) => i);
        final direction = ascending ? 1 : -1;
        switch (sort) {
          case TensorSort.file:
            return ascending ? order : order.reversed.toList();
          case TensorSort.name:
            final keys = _naturalKeys;
            order.sort((a, b) => direction * keys[a].compareTo(keys[b]));
          case TensorSort.size || TensorSort.parameters:
            final values = sort == TensorSort.size ? bytes : elements;
            order.sort((a, b) {
              final byValue = direction * values[a].compareTo(values[b]);
              return byValue != 0 ? byValue : a - b;
            });
        }
        return order;
      }();

  /// Indices of the tensors that pass [filter], in the chosen order.
  List<int> visible(TensorFilter filter, TensorSort sort, bool ascending) {
    final order = _order(sort, ascending);
    if (!filter.isActive) return order;
    // Every word of the query must appear in the name.
    final words = filter.query.toLowerCase().split(' ')
      ..removeWhere((w) => w.isEmpty);
    bool passes(int i) {
      final tensor = tensors[i];
      if (filter.dtype != null && tensor.dtype != filter.dtype) return false;
      if (filter.rank case final rank?) {
        final actual = tensor.shape?.length ?? 0;
        if (rank == TensorFilter.maxRankChoice
            ? actual < rank
            : actual != rank) {
          return false;
        }
      }
      if (!filter.size.accepts(bytes[i])) return false;
      for (final word in words) {
        if (!_lower[i].contains(word)) return false;
      }
      return true;
    }

    return [
      for (final i in order)
        if (passes(i)) i,
    ];
  }

  static int _lastSeparator(String name) {
    final dot = name.lastIndexOf('.');
    final slash = name.lastIndexOf('/');
    return dot > slash ? dot : slash;
  }

  /// The prefix a tensor is filed under; empty for none.
  String groupOf(int index) {
    final tensor = tensors[index];
    if (tensor.group case final group?) return group;
    final cut = _lastSeparator(tensor.name);
    return cut <= 0 ? '' : tensor.name.substring(0, cut);
  }

  static final _separator = RegExp(r'[./]');

  /// The name without the prefix of the group it is listed under.
  String _leafName(int index, String path) {
    final name = tensors[index].name;
    return path.isNotEmpty &&
            name.length > path.length + 1 &&
            name.replaceAll('/', '.').startsWith('$path.')
        ? name.substring(path.length + 1)
        : name;
  }

  _Group _tree(List<int> indices, TensorSort sort, bool ascending) {
    final root = _Group('', '');
    final byPrefix = <String, List<_Group>>{};
    for (final i in indices) {
      final prefix = groupOf(i);
      final chain = byPrefix[prefix] ??= () {
        final chain = <_Group>[root];
        if (prefix.isEmpty) return chain;
        var path = '';
        for (final segment in prefix.split(_separator)) {
          path = path.isEmpty ? segment : '$path.$segment';
          final parent = chain.last;
          chain.add(
            parent.groups[segment] ??= () {
              final group = _Group(path, segment);
              parent.children.add(group);
              return group;
            }(),
          );
        }
        return chain;
      }();
      for (final group in chain) {
        group.count++;
        group.parameters += elements[i];
        group.bytes += bytes[i];
      }
      chain.last.children.add(i);
    }
    _finish(root, sort, ascending);
    return root;
  }

  /// Joins chains of single groups into one line and, when sorting by a
  /// quantity, orders groups by their totals.
  void _finish(_Group group, TensorSort sort, bool ascending) {
    for (var i = 0; i < group.children.length; i++) {
      var child = group.children[i];
      if (child is! _Group) continue;
      while (child is _Group &&
          child.children.length == 1 &&
          child.children.single is _Group) {
        final only = child.children.single as _Group
          ..label = '${child.label}.${(child.children.single as _Group).label}';
        child = group.children[i] = only;
      }
      final folder = child as _Group;
      _finish(folder, sort, ascending);
      // A folder holding one tensor (`q_proj` with its `weight`) is noise.
      if (folder.children.length == 1 && folder.children.single is int) {
        group.children[i] = folder.children.single;
      }
    }
    if (sort != TensorSort.size && sort != TensorSort.parameters) return;
    int weight(Object child) => switch (child) {
      final _Group g => sort == TensorSort.size ? g.bytes : g.parameters,
      _ => (sort == TensorSort.size ? bytes : elements)[child as int],
    };
    final direction = ascending ? 1 : -1;
    group.children.sort((a, b) => direction * weight(a).compareTo(weight(b)));
  }

  /// Builds the grouped view of [indices]; [rows] then lists what is open.
  GroupedTensors group(List<int> indices, TensorSort sort, bool ascending) =>
      GroupedTensors._(this, _tree(indices, sort, ascending));
}

class GroupedTensors {
  GroupedTensors._(this._catalog, this._root);

  final TensorCatalog _catalog;
  final _Group _root;

  /// Every group path, outermost first.
  Iterable<String> get paths sync* {
    final pending = <_Group>[_root];
    while (pending.isNotEmpty) {
      final group = pending.removeLast();
      for (final child in group.children.whereType<_Group>()) {
        yield child.path;
        pending.add(child);
      }
    }
  }

  List<String> get topPaths => [
    for (final child in _root.children.whereType<_Group>()) child.path,
  ];

  List<BrowserRow> rows(bool Function(String path) isExpanded) {
    final rows = <BrowserRow>[];
    void walk(_Group group, int depth) {
      for (final child in group.children) {
        if (child is _Group) {
          final expanded = isExpanded(child.path);
          rows.add(
            GroupRow(
              depth,
              path: child.path,
              label: child.label,
              count: child.count,
              parameters: child.parameters,
              bytes: child.bytes,
              expanded: expanded,
            ),
          );
          if (expanded) walk(child, depth + 1);
        } else {
          final index = child as int;
          rows.add(
            TensorRow(depth, index, _catalog._leafName(index, group.path)),
          );
        }
      }
    }

    walk(_root, 0);
    return rows;
  }
}
