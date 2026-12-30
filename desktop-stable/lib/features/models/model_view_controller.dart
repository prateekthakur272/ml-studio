import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../core/persistence/workspace_state.dart';
import 'tensors/tensor_data_source.dart';

typedef GraphLoader = Future<Uint8List> Function();

/// One open model tab: the parsed IR, the shown graph and the selection.
class ModelViewController extends ChangeNotifier {
  ModelViewController(this._loadBytes, {ModelViewSaved? saved})
    : _saved = saved {
    horizontal = saved?.horizontal ?? false;
  }

  /// How the view was left last time; used once, when the graph first appears.
  ModelViewSaved? _saved;

  final GraphLoader _loadBytes;
  final viewport = GraphViewportController();

  /// Where stored tensor values are read from, when a worker can read them.
  TensorDataSource? tensorSource;

  ModelIr? ir;
  IrGraph? graph;
  GraphScene? scene;
  AppError? error;
  bool loading = false;
  String? selectedId;
  String query = '';

  /// Layers run left to right instead of top to bottom.
  bool horizontal = false;
  bool showEdgeLabels = false;

  /// Dim everything but the selected node's upstream and downstream nodes.
  bool highlightLineage = true;
  final categories = <OperatorCategory>{};
  String? operatorFilter;
  final _scenes = <String, GraphScene>{};
  bool _disposed = false;

  /// The file lists tensors but no operators: there is no graph to draw.
  bool get isWeightsOnly => ir != null && ir!.graphs.first.nodes.isEmpty;

  Future<void> load() async {
    if (loading) return;
    loading = true;
    error = null;
    _notify();
    try {
      final bytes = await _loadBytes();
      // Decoding and layout run off the UI thread.
      ir = await _parse(bytes);
      _scenes.clear();
      if (isWeightsOnly) {
        // No scene: a tensor list of 200,000 entries is not copied around.
        graph = ir!.graphs.first;
        scene = null;
      } else {
        await showGraph(ir!.graphs.first.id);
        _applySaved();
      }
    } on AppError catch (failure) {
      error = failure;
    } catch (failure) {
      // Also a malformed document, which fails with a type error.
      error = AppError(
        ErrorCode.internalError,
        'The model graph could not be read.',
        component: 'models',
        details: '$failure',
      );
    }
    loading = false;
    _notify();
  }

  /// Puts the zoom, pan and selection of an earlier visit back, if the node is still there.
  void _applySaved() {
    final saved = _saved;
    _saved = null;
    final shown = scene;
    if (saved == null || shown == null) return;
    final node = saved.selected;
    if (node != null && shown.indexOf(node) >= 0) {
      selectedId = node;
      _refreshFocus();
    }
    viewport.restore(saved.scale, Offset(saved.dx, saved.dy), shown);
  }

  /// The view as it is now, to be kept; null while there is no graph to look at.
  ModelViewSaved? snapshot(String? signature) {
    if (scene == null) return null;
    return ModelViewSaved(
      scale: viewport.scale,
      dx: viewport.offset.dx,
      dy: viewport.offset.dy,
      horizontal: horizontal,
      selected: selectedId,
      signature: signature,
    );
  }

  static Future<ModelIr> _parse(Uint8List bytes) => Isolate.run(() {
    final ir = ModelIr.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    );
    if (ir.graphs.isEmpty) throw const FormatException('no graphs');
    return ir;
  });

  static Future<GraphScene> _build(IrGraph graph, bool horizontal) =>
      Isolate.run(() => GraphScene.build(graph, horizontal: horizontal));

  Future<void> showGraph(String id) async {
    final next = ir!.graphs.firstWhere((g) => g.id == id);
    final built = await _sceneFor(next);
    graph = next;
    scene = built;
    selectedId = null;
    _haystacks = null;
    _refreshFocus();
    _notify();
  }

  Future<GraphScene> _sceneFor(IrGraph graph) async {
    final key = '${graph.id}|$horizontal';
    return _scenes[key] ??= await _build(graph, horizontal);
  }

  /// Lays the graph out left to right ([value] true) or top to bottom.
  Future<void> setHorizontal(bool value) async {
    if (value == horizontal || graph == null) return;
    horizontal = value;
    try {
      scene = await _sceneFor(graph!);
    } on Exception {
      horizontal = !value;
      rethrow;
    }
    _refreshFocus();
    _notify();
  }

  void setEdgeLabels(bool value) {
    showEdgeLabels = value;
    _notify();
  }

  void setHighlightLineage(bool value) {
    highlightLineage = value;
    _refreshFocus();
    _notify();
  }

  /// [reveal] also moves the canvas to the node.
  void select(String? id, {bool reveal = false}) {
    selectedId = id;
    _refreshFocus();
    if (reveal && id != null) {
      final index = scene!.indexOf(id);
      if (index >= 0) viewport.centerOn(scene!.nodes[index].rect);
    }
    _notify();
  }

  /// Moves the selection to a connected node, or selects the first node when
  /// nothing is selected. Pans only if the node is out of view.
  void navigate(GraphDirection direction) {
    final current = scene;
    if (current == null || current.nodes.isEmpty) return;
    final from = selectedId == null ? -1 : current.indexOf(selectedId!);
    final target = from < 0 ? 0 : current.neighbour(from, direction);
    if (target == null) return;
    selectedId = current.nodes[target].id;
    _refreshFocus();
    viewport.ensureVisible(current.nodes[target].rect);
    _notify();
  }

  void search(String value) {
    query = value;
    _refreshFocus();
    _notify();
  }

  void toggleCategory(OperatorCategory category) {
    if (!categories.remove(category)) categories.add(category);
    _refreshFocus();
    _notify();
  }

  /// Shows only nodes of one operator type; the same type again clears it.
  void toggleOperator(String operator) {
    operatorFilter = operatorFilter == operator ? null : operator;
    _refreshFocus();
    _notify();
  }

  void clearFilters() {
    query = '';
    categories.clear();
    operatorFilter = null;
    _refreshFocus();
    _notify();
  }

  bool get hasFilter =>
      query.trim().isNotEmpty ||
      categories.isNotEmpty ||
      operatorFilter != null;

  List<String>? _haystacks;

  /// Lowercase text a search looks in: names, operators and tensor names.
  String _haystack(int index) {
    final cache = _haystacks ??= List.filled(scene!.nodes.length, '');
    if (cache[index].isNotEmpty) return cache[index];
    final node = scene!.nodes[index];
    final parts = <String>[node.title, node.subtitle];
    if (node.kind == SceneNodeKind.operator) {
      final op = graph!.nodes[node.index];
      parts
        ..add(op.sourceId ?? '')
        ..addAll(op.inputs)
        ..addAll(op.outputs);
    }
    return cache[index] = parts.join('\u0000').toLowerCase();
  }

  bool _matches(int index) {
    final node = scene!.nodes[index];
    if (categories.isNotEmpty &&
        (node.category == null || !categories.contains(node.category))) {
      return false;
    }
    if (operatorFilter != null &&
        (node.kind != SceneNodeKind.operator || node.title != operatorFilter)) {
      return false;
    }
    final needle = query.trim().toLowerCase();
    return needle.isEmpty || _haystack(index).contains(needle);
  }

  /// Nodes that match the search, category and operator filters.
  List<SceneNode> get matches {
    final nodes = scene?.nodes ?? const <SceneNode>[];
    if (!hasFilter) return nodes;
    return [
      for (final (i, node) in nodes.indexed)
        if (_matches(i)) node,
    ];
  }

  /// Nodes the canvas emphasises: the selection's lineage, else the filter
  /// matches; null when everything is shown normally.
  Set<int>? focus;

  void _refreshFocus() {
    final current = scene;
    if (current == null) {
      focus = null;
      return;
    }
    final selected = selectedId == null ? -1 : current.indexOf(selectedId!);
    if (highlightLineage && selected >= 0) {
      focus = current.lineage(selected);
    } else if (hasFilter) {
      focus = {
        for (var i = 0; i < current.nodes.length; i++)
          if (_matches(i)) i,
      };
    } else {
      focus = null;
    }
  }

  /// Upstream and downstream counts of the selected node.
  (int, int)? get lineageCounts {
    final current = scene;
    final selected = selectedId == null ? -1 : current?.indexOf(selectedId!);
    if (current == null || selected == null || selected < 0) return null;
    return (
      current.upstream(selected).length,
      current.downstream(selected).length,
    );
  }

  /// Scene id of what produces [tensor]: a node or a graph input.
  String? producerOf(String tensor) {
    final g = graph;
    if (g == null) return null;
    if (g.producers[tensor] case final node?) return node.id;
    final input = g.inputs.indexWhere((t) => t.name == tensor);
    return input < 0 ? null : 'input:$input';
  }

  /// Scene ids of what reads [tensor]: nodes and graph outputs.
  List<String> consumersOf(String tensor) {
    final g = graph;
    if (g == null) return const [];
    return [
      for (final node in g.consumers[tensor] ?? const <IrNode>[]) node.id,
      for (final (i, t) in g.outputs.indexed)
        if (t.name == tensor) 'output:$i',
    ];
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    viewport.dispose();
    super.dispose();
  }
}
