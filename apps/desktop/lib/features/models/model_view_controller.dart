import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

typedef GraphLoader = Future<Uint8List> Function();

/// One open model tab: the parsed IR, the shown graph and the selection.
class ModelViewController extends ChangeNotifier {
  ModelViewController(this._loadBytes);

  final GraphLoader _loadBytes;
  final viewport = GraphViewportController();

  ModelIr? ir;
  IrGraph? graph;
  GraphScene? scene;
  AppError? error;
  bool loading = false;
  String? selectedId;
  String query = '';
  final _scenes = <String, GraphScene>{};
  bool _disposed = false;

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
      await showGraph(ir!.graphs.first.id);
    } on AppError catch (failure) {
      error = failure;
    } on Exception catch (failure) {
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

  static Future<ModelIr> _parse(Uint8List bytes) => Isolate.run(
    () => ModelIr.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    ),
  );

  static Future<GraphScene> _build(IrGraph graph) =>
      Isolate.run(() => GraphScene.build(graph));

  Future<void> showGraph(String id) async {
    final next = ir!.graphs.firstWhere((g) => g.id == id);
    final built = _scenes[id] ??= await _build(next);
    graph = next;
    scene = built;
    selectedId = null;
    _notify();
  }

  /// [reveal] also moves the canvas to the node.
  void select(String? id, {bool reveal = false}) {
    selectedId = id;
    if (reveal && id != null) {
      final index = scene!.indexOf(id);
      if (index >= 0) viewport.centerOn(scene!.nodes[index].rect);
    }
    _notify();
  }

  void search(String value) {
    query = value;
    _notify();
  }

  /// Nodes whose name or operator contains [query].
  List<SceneNode> get matches {
    final needle = query.trim().toLowerCase();
    final nodes = scene?.nodes ?? const <SceneNode>[];
    if (needle.isEmpty) return nodes;
    return [
      for (final node in nodes)
        if (node.title.toLowerCase().contains(needle) ||
            node.subtitle.toLowerCase().contains(needle))
          node,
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
