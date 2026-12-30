import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'project_app_files.dart';

/// What the desktop app remembers about how one project was left: which editors were open, which navigator and
/// inspector tab was showing, how a model's graph was zoomed. It is the app's own state, kept in the app's folder
/// (`<app data>/projects/<key>/workspace.json`), never in the project, and it holds no secret and no content of a
/// file. Every value is checked when read, so a hand-edited or damaged file can only fall back to defaults.
@immutable
class WorkspaceState {
  const WorkspaceState({
    this.openTabs = const [],
    this.activeTab,
    this.navigator = 'project',
    this.inspector = 'details',
    this.section = 'general',
    this.collapsed = const [],
    this.models = const {},
    this.playgrounds = const {},
    this.datasets = const {},
  });

  static const version = 1;
  static const maxTabs = 50;
  static const maxEntries = 100;
  static const _maxText = 300;

  /// Tab ids in the order they were open.
  final List<String> openTabs;
  final String? activeTab;

  /// `project`, `find`, `issues` or `runs`; the shell ignores a name it does not know.
  final String navigator;

  /// `details`, `help` or `history`.
  final String inspector;

  /// The tab of the project editor.
  final String section;

  /// Groups of the project pane (data, models, experiments, automations, notebooks) that were folded; the others are open.
  final List<String> collapsed;

  /// Per model (by its artifact id): how its graph was left.
  final Map<String, ModelViewSaved> models;

  /// Per model (by its artifact id): how its input was left.
  final Map<String, PlaygroundSaved> playgrounds;

  /// Per dataset (by its id): how its view was left.
  final Map<String, DatasetSaved> datasets;

  WorkspaceState copyWith({
    List<String>? openTabs,
    String? Function()? activeTab,
    String? navigator,
    String? inspector,
    String? section,
    List<String>? collapsed,
    Map<String, ModelViewSaved>? models,
    Map<String, PlaygroundSaved>? playgrounds,
    Map<String, DatasetSaved>? datasets,
  }) => WorkspaceState(
    openTabs: openTabs ?? this.openTabs,
    activeTab: activeTab == null ? this.activeTab : activeTab(),
    navigator: navigator ?? this.navigator,
    inspector: inspector ?? this.inspector,
    section: section ?? this.section,
    collapsed: collapsed ?? this.collapsed,
    models: models ?? this.models,
    playgrounds: playgrounds ?? this.playgrounds,
    datasets: datasets ?? this.datasets,
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'openTabs': openTabs,
    'activeTab': activeTab,
    'navigator': navigator,
    'inspector': inspector,
    'section': section,
    'collapsed': collapsed,
    'models': {for (final e in models.entries) e.key: e.value.toJson()},
    'playgrounds': {
      for (final e in playgrounds.entries) e.key: e.value.toJson(),
    },
    'datasets': {for (final e in datasets.entries) e.key: e.value.toJson()},
  };

  static String? _text(Object? v, {bool empty = false}) =>
      v is String && (empty || v.isNotEmpty) && v.length <= _maxText ? v : null;

  static List<String> _texts(Object? v, int limit) => [
    if (v is List)
      for (final t in v) ?_text(t),
  ].take(limit).toList();

  /// Reads a saved object, keeping what is valid.
  factory WorkspaceState.fromJson(Map<String, Object?> json) {
    final tabs = _texts(json['openTabs'], maxTabs);
    final active = _text(json['activeTab']);
    Map<String, T> keyed<T>(Object? v, T? Function(Object?) read) {
      final out = <String, T>{};
      if (v is Map) {
        for (final e in v.entries) {
          final key = _text('${e.key}');
          final value = read(e.value);
          if (key != null && value != null && out.length < maxEntries) {
            out[key] = value;
          }
        }
      }
      return out;
    }

    return WorkspaceState(
      openTabs: tabs,
      activeTab: active != null && tabs.contains(active) ? active : null,
      navigator: _text(json['navigator']) ?? 'project',
      inspector: _text(json['inspector']) ?? 'details',
      section: _text(json['section']) ?? 'general',
      collapsed: _texts(json['collapsed'], 40),
      models: keyed(json['models'], ModelViewSaved.fromJson),
      playgrounds: keyed(json['playgrounds'], PlaygroundSaved.fromJson),
      datasets: keyed(json['datasets'], DatasetSaved.fromJson),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WorkspaceState &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// How a model's graph was left: zoom, where it was panned to, the layout direction and the selected node. It is
/// only meaningful for the same file, so [signature] (its size and modification time) is kept and a changed file
/// gets a fresh fit instead.
@immutable
class ModelViewSaved {
  const ModelViewSaved({
    required this.scale,
    required this.dx,
    required this.dy,
    this.horizontal = false,
    this.selected,
    this.signature,
  });

  static const minScale = 0.005;
  static const maxScale = 3.0;
  static const _far = 1e6;

  final double scale;
  final double dx;
  final double dy;
  final bool horizontal;
  final String? selected;
  final String? signature;

  Map<String, Object?> toJson() => {
    'scale': scale,
    'dx': dx,
    'dy': dy,
    'horizontal': horizontal,
    'selected': selected,
    'signature': signature,
  };

  static ModelViewSaved? fromJson(Object? source) {
    if (source is! Map) return null;
    double? number(Object? v, double low, double high) =>
        v is num && v.isFinite ? v.toDouble().clamp(low, high) : null;
    final scale = number(source['scale'], minScale, maxScale);
    final dx = number(source['dx'], -_far, _far);
    final dy = number(source['dy'], -_far, _far);
    if (scale == null || dx == null || dy == null) return null;
    return ModelViewSaved(
      scale: scale,
      dx: dx,
      dy: dy,
      horizontal: source['horizontal'] == true,
      selected: WorkspaceState._text(source['selected']),
      signature: WorkspaceState._text(source['signature']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ModelViewSaved &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// How a model's input was left (shared by its Playground, Benchmark and Compare panels). Never the picture, the text
/// or the labels: only which input kind and which provider.
@immutable
class PlaygroundSaved {
  const PlaygroundSaved({this.mode, this.provider});

  final String? mode;
  final String? provider;

  Map<String, Object?> toJson() => {'mode': mode, 'provider': provider};

  static PlaygroundSaved? fromJson(Object? source) {
    if (source is! Map) return null;
    return PlaygroundSaved(
      mode: WorkspaceState._text(source['mode']),
      provider: WorkspaceState._text(source['provider'], empty: true),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaygroundSaved &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// How a dataset's view was left: the view, the filters, whether the pictures show their annotations, and their size.
/// Never the samples themselves.
@immutable
class DatasetSaved {
  const DatasetSaved({
    this.section = 'samples',
    this.split = '',
    this.classIndex,
    this.problemsOnly = false,
    this.annotated = false,
    this.thumb = 'medium',
  });

  final String section;
  final String split;
  final int? classIndex;
  final bool problemsOnly;
  final bool annotated;
  final String thumb;

  Map<String, Object?> toJson() => {
    'section': section,
    'split': split,
    'classIndex': classIndex,
    'problemsOnly': problemsOnly,
    'annotated': annotated,
    'thumb': thumb,
  };

  static DatasetSaved? fromJson(Object? source) {
    if (source is! Map) return null;
    final index = source['classIndex'];
    return DatasetSaved(
      section: WorkspaceState._text(source['section']) ?? 'samples',
      split: WorkspaceState._text(source['split'], empty: true) ?? '',
      classIndex: index is int && index >= 0 && index < 1e6 ? index : null,
      problemsOnly: source['problemsOnly'] == true,
      annotated: source['annotated'] == true,
      thumb: WorkspaceState._text(source['thumb']) ?? 'medium',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DatasetSaved &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// The file of one project's [WorkspaceState]. Writes are put off a moment and merged, so dragging a graph does not
/// write a file per frame, and `flush` writes at once (when a project closes or the app quits).
class WorkspaceStore {
  WorkspaceStore(
    this.projectRoot, {
    this.delay = const Duration(milliseconds: 400),
  });

  final String projectRoot;
  final Duration delay;
  Timer? _timer;
  WorkspaceState? _pending;
  WorkspaceState? _written;

  File get file => ProjectAppFiles.file(projectRoot, 'workspace.json');

  /// What was saved, or null when there is nothing (or nothing usable: a file that cannot be read is set aside as
  /// `workspace.json.corrupt`, so it is not read again and not lost).
  WorkspaceState? load() {
    final f = file;
    if (!f.existsSync()) return null;
    try {
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map<String, Object?>) throw const FormatException();
      final state = WorkspaceState.fromJson(decoded);
      _written = state;
      return state;
    } on Object {
      try {
        f.renameSync('${f.path}.corrupt');
      } on FileSystemException {
        // Left where it is.
      }
      return null;
    }
  }

  /// Keeps [state]; written after a moment, unless it is what is already there.
  void save(WorkspaceState state) {
    if (state == _written && _pending == null) return;
    _pending = state;
    _timer?.cancel();
    _timer = Timer(delay, flush);
  }

  /// Writes what is waiting.
  void flush() {
    _timer?.cancel();
    _timer = null;
    final state = _pending;
    if (state == null) return;
    _pending = null;
    if (state == _written) return;
    ProjectAppFiles.write(file, state.toJson());
    _written = state;
  }

  void dispose() => flush();
}
