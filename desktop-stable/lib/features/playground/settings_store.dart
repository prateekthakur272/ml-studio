import 'dart:convert';
import 'dart:io';

/// Where a playground keeps what the user set, so it is there next time. A
/// project's own file, so it goes with the project.
abstract interface class PlaygroundSettingsStore {
  /// What was saved for [key], or null.
  Map<String, Object?>? load(String key);

  void save(String key, Map<String, Object?> settings);
}

/// `playground.json` in the app's folder for the project: one entry per model.
class FileSettingsStore implements PlaygroundSettingsStore {
  FileSettingsStore(this.path);

  final String path;

  Map<String, Object?> _read() {
    try {
      final decoded = jsonDecode(File(path).readAsStringSync());
      return decoded is Map<String, Object?> ? decoded : {};
    } on Object {
      return {}; // missing, or broken by hand: start again
    }
  }

  @override
  Map<String, Object?>? load(String key) {
    final found = _read()[key];
    return found is Map<String, Object?> ? found : null;
  }

  @override
  void save(String key, Map<String, Object?> settings) {
    try {
      final all = _read()..[key] = settings;
      final file = File(path)..parent.createSync(recursive: true);
      final temporary = File('$path.part')
        ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(all));
      temporary.renameSync(file.path);
    } on FileSystemException {
      // A read-only folder only means the settings are not kept.
    }
  }
}
