import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;

import '../log.dart';

const _schemaVersion = 1;

Map<String, dynamic>? _object(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry('$k', v)) : null;

double _number(
  Object? value,
  double fallback, {
  double min = 0,
  double max = 100000,
}) {
  if (value is! num || !value.isFinite) return fallback;
  return value.toDouble().clamp(min, max);
}

bool _flag(Object? value, bool fallback) => value is bool ? value : fallback;

/// User choices changed in Settings. Saved immediately.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.checkForUpdatesOnLaunch = true,
    this.reopenLastProject = true,
  });

  final ThemeMode themeMode;

  /// Contacts github.com once at launch. Disclosed in Settings.
  final bool checkForUpdatesOnLaunch;
  final bool reopenLastProject;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? checkForUpdatesOnLaunch,
    bool? reopenLastProject,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    checkForUpdatesOnLaunch:
        checkForUpdatesOnLaunch ?? this.checkForUpdatesOnLaunch,
    reopenLastProject: reopenLastProject ?? this.reopenLastProject,
  );

  Map<String, Object?> toJson() => {
    'version': _schemaVersion,
    'themeMode': themeMode.name,
    'checkForUpdatesOnLaunch': checkForUpdatesOnLaunch,
    'reopenLastProject': reopenLastProject,
  };

  /// Unknown or invalid fields fall back to their defaults.
  factory AppSettings.fromJson(Map<String, dynamic>? json) {
    const defaults = AppSettings();
    if (json == null) return defaults;
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == json['themeMode'],
        orElse: () => defaults.themeMode,
      ),
      checkForUpdatesOnLaunch: _flag(
        json['checkForUpdatesOnLaunch'],
        defaults.checkForUpdatesOnLaunch,
      ),
      reopenLastProject: _flag(
        json['reopenLastProject'],
        defaults.reopenLastProject,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// Position and size of the window in the platform's own coordinates.
@immutable
class WindowFrame {
  const WindowFrame(this.x, this.y, this.width, this.height);

  static const minWidth = 780.0;
  static const minHeight = 500.0;

  final double x;
  final double y;
  final double width;
  final double height;

  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };

  /// Null when the data is missing, not finite, or implausibly small.
  static WindowFrame? fromJson(Object? source) {
    final json = _object(source);
    if (json == null) return null;
    final values = [
      for (final k in ['x', 'y', 'width', 'height']) json[k],
    ];
    if (values.any((v) => v is! num || !v.isFinite)) return null;
    final [x, y, w, h] = [for (final v in values) (v as num).toDouble()];
    if (w < minWidth || h < minHeight) return null;
    return WindowFrame(x, y, w, h);
  }

  @override
  bool operator ==(Object other) =>
      other is WindowFrame &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}

/// The tabs a project had open, as the app remembers them: the app's own state, kept by the project's folder.
@immutable
class SavedTabs {
  const SavedTabs({this.open = const [], this.active});

  final List<String> open;
  final String? active;

  Map<String, Object?> toJson() => {'open': open, 'active': active};

  static SavedTabs? fromJson(Object? source) {
    final json = _object(source);
    if (json == null) return null;
    final open = json['open'];
    if (open is! List) return null;
    final names = [
      for (final t in open)
        if (t is String && t.isNotEmpty && t.length <= 200) t,
    ];
    final active = json['active'];
    return SavedTabs(
      open: names.take(50).toList(),
      active: active is String && names.contains(active) ? active : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SavedTabs &&
      other.active == active &&
      jsonEncode(other.open) == jsonEncode(open);

  @override
  int get hashCode => Object.hash(active, jsonEncode(open));
}

/// Layout and session facts remembered between launches. Saved shortly after
/// they change.
@immutable
class UiState {
  const UiState({
    this.leftWidth = 240,
    this.rightWidth = 260,
    this.bottomHeight = 220,
    this.showLeft = true,
    this.showRight = true,
    this.showBottom = false,
    this.rightPane = 'inspector',
    this.window,
    this.lastProjectId,
    this.dismissedUpdateVersion,
    this.tabs = const {},
  });

  /// Ranges match the splitters in the workspace shell.
  static const leftRange = (180.0, 380.0);
  static const rightRange = (200.0, 420.0);
  static const bottomRange = (120.0, 600.0);

  final double leftWidth;
  final double rightWidth;
  final double bottomHeight;
  final bool showLeft;
  final bool showRight;
  final bool showBottom;

  /// Name of the pane shown on the right, validated by the shell.
  final String rightPane;
  final WindowFrame? window;

  /// The project that was open when the app last ran; null after the user
  /// returned to the start screen.
  final String? lastProjectId;

  /// The newest version the user chose "Later" for.
  final String? dismissedUpdateVersion;

  /// The tabs each project had open, by the project's folder.
  final Map<String, SavedTabs> tabs;

  UiState copyWith({
    double? leftWidth,
    double? rightWidth,
    double? bottomHeight,
    bool? showLeft,
    bool? showRight,
    bool? showBottom,
    String? rightPane,
    WindowFrame? window,
    String? Function()? lastProjectId,
    String? Function()? dismissedUpdateVersion,
    Map<String, SavedTabs>? tabs,
  }) => UiState(
    leftWidth: leftWidth ?? this.leftWidth,
    rightWidth: rightWidth ?? this.rightWidth,
    bottomHeight: bottomHeight ?? this.bottomHeight,
    showLeft: showLeft ?? this.showLeft,
    showRight: showRight ?? this.showRight,
    showBottom: showBottom ?? this.showBottom,
    rightPane: rightPane ?? this.rightPane,
    window: window ?? this.window,
    lastProjectId: lastProjectId == null ? this.lastProjectId : lastProjectId(),
    dismissedUpdateVersion: dismissedUpdateVersion == null
        ? this.dismissedUpdateVersion
        : dismissedUpdateVersion(),
    tabs: tabs ?? this.tabs,
  );

  Map<String, Object?> toJson() => {
    'version': _schemaVersion,
    'leftWidth': leftWidth,
    'rightWidth': rightWidth,
    'bottomHeight': bottomHeight,
    'showLeft': showLeft,
    'showRight': showRight,
    'showBottom': showBottom,
    'rightPane': rightPane,
    'window': window?.toJson(),
    'lastProjectId': lastProjectId,
    'dismissedUpdateVersion': dismissedUpdateVersion,
    'tabs': {for (final e in tabs.entries) e.key: e.value.toJson()},
  };

  factory UiState.fromJson(Map<String, dynamic>? json) {
    const d = UiState();
    if (json == null) return d;
    String? text(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    return UiState(
      leftWidth: _number(
        json['leftWidth'],
        d.leftWidth,
        min: leftRange.$1,
        max: leftRange.$2,
      ),
      rightWidth: _number(
        json['rightWidth'],
        d.rightWidth,
        min: rightRange.$1,
        max: rightRange.$2,
      ),
      bottomHeight: _number(
        json['bottomHeight'],
        d.bottomHeight,
        min: bottomRange.$1,
        max: bottomRange.$2,
      ),
      showLeft: _flag(json['showLeft'], d.showLeft),
      showRight: _flag(json['showRight'], d.showRight),
      showBottom: _flag(json['showBottom'], d.showBottom),
      rightPane: text('rightPane') ?? d.rightPane,
      window: WindowFrame.fromJson(json['window']),
      lastProjectId: text('lastProjectId'),
      dismissedUpdateVersion: text('dismissedUpdateVersion'),
      tabs: _tabs(json['tabs']),
    );
  }

  static Map<String, SavedTabs> _tabs(Object? source) {
    final saved = _object(source);
    if (saved == null) return const {};
    final out = <String, SavedTabs>{};
    for (final e in saved.entries) {
      final tabs = SavedTabs.fromJson(e.value);
      if (tabs != null) out[e.key] = tabs;
    }
    return out;
  }

  // Compared as JSON because the window frame is a nested value.
  @override
  bool operator ==(Object other) =>
      other is UiState && jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// Reads and writes the two preference files in one directory.
///
/// Writes go to a temporary file first and are then renamed over the target,
/// so a crash never leaves half a file. A file that cannot be parsed is moved
/// aside as `*.corrupt` and defaults are used.
class PreferencesStore {
  PreferencesStore(this.directory, [this._log]);

  final Directory directory;
  final LogStore? _log;

  File get _settingsFile => File(p.join(directory.path, 'settings.json'));
  File get _stateFile => File(p.join(directory.path, 'state.json'));

  AppSettings loadSettings() => AppSettings.fromJson(_read(_settingsFile));

  UiState loadState() => UiState.fromJson(_read(_stateFile));

  /// Returns false when the write failed; the failure is logged.
  bool saveSettings(AppSettings settings) =>
      _write(_settingsFile, settings.toJson());

  bool saveState(UiState state) => _write(_stateFile, state.toJson());

  Map<String, dynamic>? _read(File file) {
    try {
      if (!file.existsSync()) return null;
      final parsed = _object(jsonDecode(file.readAsStringSync()));
      if (parsed != null) return parsed;
      throw const FormatException('expected a JSON object');
    } on Exception catch (error) {
      _log?.record(
        'warning',
        'preferences',
        'PREFERENCES_RESET',
        '${p.basename(file.path)} could not be read ($error); using defaults',
      );
      _quarantine(file);
      return null;
    }
  }

  void _quarantine(File file) {
    try {
      file.renameSync('${file.path}.corrupt');
    } on FileSystemException {
      // Leave it; the next successful save replaces it.
    }
  }

  bool _write(File file, Map<String, Object?> json) {
    try {
      directory.createSync(recursive: true);
      final temporary = File('${file.path}.tmp');
      temporary.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(json),
        flush: true,
      );
      temporary.renameSync(file.path);
      return true;
    } on FileSystemException catch (error) {
      _log?.record(
        'error',
        'preferences',
        'PREFERENCES_SAVE_FAILED',
        '${p.basename(file.path)}: ${error.message}',
      );
      return false;
    }
  }
}

/// The app's settings and remembered UI state.
///
/// Settings are written at once. UI state changes in bursts (dragging a
/// splitter, resizing the window), so it is written after [saveDelay] of quiet
/// and on [flush].
class Preferences extends ChangeNotifier {
  Preferences(this._store, {this.saveDelay = const Duration(milliseconds: 400)})
    : settings = _store?.loadSettings() ?? const AppSettings(),
      state = _store?.loadState() ?? const UiState();

  /// Keeps everything in memory. For tests and the app before it is wired up.
  Preferences.inMemory({AppSettings? settings, UiState? state})
    : _store = null,
      saveDelay = Duration.zero,
      settings = settings ?? const AppSettings(checkForUpdatesOnLaunch: false),
      state = state ?? const UiState();

  final PreferencesStore? _store;
  final Duration saveDelay;
  Timer? _timer;
  bool _stateDirty = false;

  AppSettings settings;
  UiState state;

  void updateSettings(AppSettings Function(AppSettings current) change) {
    final next = change(settings);
    if (next == settings) return;
    settings = next;
    _store?.saveSettings(next);
    notifyListeners();
  }

  void updateState(UiState Function(UiState current) change) {
    final next = change(state);
    if (next == state) return;
    state = next;
    _stateDirty = true;
    _timer?.cancel();
    if (_store != null) _timer = Timer(saveDelay, flush);
    notifyListeners();
  }

  /// Writes pending UI state now. Call before the app exits.
  void flush() {
    _timer?.cancel();
    if (_stateDirty) {
      _stateDirty = false;
      _store?.saveState(state);
    }
  }

  @override
  void dispose() {
    flush();
    super.dispose();
  }
}
