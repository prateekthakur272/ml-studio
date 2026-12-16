import 'dart:math';
import 'dart:ui';

/// Width of every node and the smallest node height.
const nodeSize = Size(220, 44);
const _gapAcross = 28.0;
const _gapAlong = 48.0;
const _gapAlongHorizontal = 96.0;

/// Layered layout, roughly linear in nodes plus edges per sweep. Returns the
/// top-left corner of each node. Cycles are tolerated.
///
/// Layers run top to bottom, or left to right when [horizontal]. [sizes] gives
/// each node's size (default [nodeSize]); a layer is as deep as its largest node.
List<Offset> layeredLayout(
  int count,
  List<(int, int)> edges, {
  List<Size>? sizes,
  bool horizontal = false,
}) {
  final next = List.generate(count, (_) => <int>[]);
  final previous = List.generate(count, (_) => <int>[]);
  final waiting = List.filled(count, 0);
  for (final (from, to) in edges) {
    next[from].add(to);
    previous[to].add(from);
    waiting[to]++;
  }

  // Longest-path layering in topological order.
  final layer = List.filled(count, 0);
  final done = List.filled(count, false);
  final queue = [
    for (var i = 0; i < count; i++)
      if (waiting[i] == 0) i,
  ];
  var head = 0;
  var unvisited = 0;
  while (true) {
    while (head < queue.length) {
      final node = queue[head++];
      done[node] = true;
      for (final child in next[node]) {
        if (done[child]) continue;
        layer[child] = max(layer[child], layer[node] + 1);
        if (--waiting[child] == 0) queue.add(child);
      }
    }
    // Anything left is on or behind a cycle: release the first such node.
    while (unvisited < count && (done[unvisited] || waiting[unvisited] == 0)) {
      unvisited++;
    }
    if (unvisited == count) break;
    waiting[unvisited] = 0;
    queue.add(unvisited);
  }

  final layers = <List<int>>[];
  for (final node in queue) {
    while (layers.length <= layer[node]) {
      layers.add([]);
    }
    layers[layer[node]].add(node);
  }

  // Barycenter sweeps to reduce edge crossings.
  final slot = List.filled(count, 0.0);
  void number(List<int> nodes) {
    for (var i = 0; i < nodes.length; i++) {
      slot[nodes[i]] = i - (nodes.length - 1) / 2;
    }
  }

  layers.forEach(number);
  for (var sweep = 0; sweep < 4; sweep++) {
    final down = sweep.isEven;
    final neighbours = down ? previous : next;
    for (final nodes in down ? layers : layers.reversed) {
      final key = {
        for (final node in nodes)
          node: neighbours[node].isEmpty
              ? slot[node]
              : neighbours[node].fold(0.0, (sum, n) => sum + slot[n]) /
                    neighbours[node].length,
      };
      nodes.sort((a, b) => key[a]!.compareTo(key[b]!));
      number(nodes);
    }
  }

  Size sizeOf(int node) => sizes?[node] ?? nodeSize;
  double along(Size size) => horizontal ? size.width : size.height;
  double across(Size size) => horizontal ? size.height : size.width;

  // Each layer starts where the previous one ends.
  final start = List.filled(layers.length, 0.0);
  var pitch = 0.0;
  var cursor = 0.0;
  final gap = horizontal ? _gapAlongHorizontal : _gapAlong;
  for (var l = 0; l < layers.length; l++) {
    start[l] = cursor;
    var depth = 0.0;
    for (final node in layers[l]) {
      depth = max(depth, along(sizeOf(node)));
      pitch = max(pitch, across(sizeOf(node)));
    }
    cursor += depth + gap;
  }
  pitch += _gapAcross;

  return [
    for (var i = 0; i < count; i++)
      horizontal
          ? Offset(start[layer[i]], slot[i] * pitch - sizeOf(i).height / 2)
          : Offset(slot[i] * pitch - sizeOf(i).width / 2, start[layer[i]]),
  ];
}
