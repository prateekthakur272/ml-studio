import 'package:flutter/foundation.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const presetTabPrefix = 'preset:';

/// The kinds of run a preset is for, as the host keeps them.
const presetKinds = <(String, String)>[
  ('train', 'Training'),
  ('evaluate', 'Evaluation'),
  ('convert', 'Conversion'),
];

/// Saved settings for a kind of run: a name, a line about it, and the settings.
class Preset {
  Preset({
    required this.kind,
    required this.name,
    this.description = '',
    Map<String, Object?>? config,
  }) : config = config ?? {};

  final String kind;
  final String name;
  String description;
  Map<String, Object?> config;

  factory Preset.fromJson(Map<String, Object?> json) => Preset(
    kind: '${json['kind']}',
    name: '${json['name']}',
    description: '${json['description'] ?? ''}',
    config: _copy(json['config'] ?? const {}) as Map<String, Object?>,
  );

  Preset copy() => Preset(
    kind: kind,
    name: name,
    description: description,
    config: _copy(config) as Map<String, Object?>,
  );

  /// The tab that shows it.
  String get tab => '$presetTabPrefix$kind/$name';

  static Object? _copy(Object? v) => switch (v) {
    Map() => {for (final e in v.entries) '${e.key}': _copy(e.value)},
    List() => [for (final i in v) _copy(i)],
    _ => v,
  };
}

/// What the presets screen needs from the host, so tests can fake it.
abstract interface class PresetsBackend {
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  );
  Future<void> save(String projectId, Preset preset);
  Future<void> delete(String projectId, String kind, String name);
}

/// Presets through the host: files in the project's `workflows/presets/<kind>` folders.
class HostPresetsBackend implements PresetsBackend {
  HostPresetsBackend(this.host);

  final HostClient host;

  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async {
    final found = (await host.call('config_list', {
      'projectId': projectId,
    }) as Map).cast<String, Object?>();
    return (
      presets: [
        for (final p in (found['presets'] as List? ?? const []))
          Preset.fromJson((p as Map).cast<String, Object?>()),
      ],
      problems: [
        for (final p in (found['problems'] as List? ?? const []))
          '${(p as Map)['file'] ?? ''}: ${p['message'] ?? p}',
      ],
    );
  }

  @override
  Future<void> save(String projectId, Preset preset) =>
      host.call('config_save', {
        'projectId': projectId,
        'kind': preset.kind,
        'name': preset.name,
        'description': preset.description,
        'config': preset.config,
      });

  @override
  Future<void> delete(String projectId, String kind, String name) => host.call(
    'config_delete',
    {'projectId': projectId, 'kind': kind, 'name': name},
  );
}

/// The presets of each project.
class PresetsController extends ChangeNotifier {
  PresetsController(this.backend);

  final PresetsBackend backend;
  final _presets = <String, List<Preset>>{};
  final _problems = <String, List<String>>{};
  final _loaded = <String>{};

  List<Preset> presetsOf(String projectId) => _presets[projectId] ?? const [];
  List<String> problemsOf(String projectId) => _problems[projectId] ?? const [];
  bool isLoaded(String projectId) => _loaded.contains(projectId);

  Preset? preset(String projectId, String kind, String name) {
    for (final p in presetsOf(projectId)) {
      if (p.kind == kind && p.name == name) return p;
    }
    return null;
  }

  Future<void> load(String projectId) async {
    try {
      final listing = await backend.list(projectId);
      _presets[projectId] = listing.presets;
      _problems[projectId] = listing.problems;
      _loaded.add(projectId);
    } on Object {
      // The folder cannot be read now; what was shown stays.
    }
    notifyListeners();
  }

  /// Saves the preset (a rename is a new file and the old one removed). Null when saved; else what the host said.
  Future<String?> save(
    String projectId,
    Preset preset, {
    String? replacing,
  }) async {
    try {
      await backend.save(projectId, preset);
      if (replacing != null && replacing != preset.name) {
        await backend.delete(projectId, preset.kind, replacing);
      }
    } on Object catch (failure) {
      return appErrorOf(failure, component: 'presets').message;
    }
    await load(projectId);
    return null;
  }

  /// A preset with the settings a new run starts with. Null when made.
  Future<String?> create(
    String projectId,
    String kind,
    String name,
    Map<String, Object?> config,
  ) => save(projectId, Preset(kind: kind, name: name, config: config));

  Future<String?> remove(String projectId, Preset preset) async {
    try {
      await backend.delete(projectId, preset.kind, preset.name);
    } on Object catch (failure) {
      return appErrorOf(failure, component: 'presets').message;
    }
    await load(projectId);
    return null;
  }

  void forget(String projectId) {
    _presets.remove(projectId);
    _problems.remove(projectId);
    _loaded.remove(projectId);
  }
}
