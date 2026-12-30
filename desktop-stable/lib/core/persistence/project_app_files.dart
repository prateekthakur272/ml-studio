import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// What the app keeps about a project that is about *the app*, not the project: the options chosen on the project's
/// screens, the sandbox choice, which notebooks are open, the playground's settings and the app's lists of tasks and runs.
/// It is in the app's own folder, `<app data>/projects/<key of the project's path>/`; the project's folder holds none of it
/// (the folder is the project's identity, and nothing is added to it).
class ProjectAppFiles {
  const ProjectAppFiles._();

  static Directory? _root;

  /// Tells where the app's folder is. Done once at start (and by tests).
  static void configure(Directory appData) {
    _root = Directory(p.join(appData.path, 'projects'));
  }

  /// The key of a folder: a hash of its normalized path.
  static String keyOf(String projectRoot) {
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final byte in utf8.encode(p.normalize(projectRoot))) {
      hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  static Directory dirOf(String projectRoot) {
    final root =
        _root ??
        Directory(p.join(Directory.systemTemp.path, 'mlstudio-app-projects'));
    return Directory(p.join(root.path, keyOf(projectRoot)));
  }

  static File file(String projectRoot, String name) =>
      File(p.join(dirOf(projectRoot).path, name));

  /// Forgets everything kept for a project (it was taken off the list).
  static void forget(String projectRoot) {
    final dir = dirOf(projectRoot);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// The JSON object in [file]; empty when it is not there or cannot be read.
  static Map<String, Object?> read(File file) {
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map<String, Object?> ? decoded : {};
    } on Object {
      return {};
    }
  }

  /// Writes whole-or-nothing: to a file beside, then renamed over. A read-only app folder only means the choice is not kept.
  static void write(File file, Object? value) {
    try {
      file.parent.createSync(recursive: true);
      final part = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      part.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(value)}\n',
        flush: true,
      );
      part.renameSync(file.path);
    } on FileSystemException {
      // Not kept.
    }
  }

  /// Every readable JSON record in [dir].
  static List<Map<String, Object?>> readAll(Directory dir) {
    if (!dir.existsSync()) return [];
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.json') &&
                  !p.basename(f.path).startsWith('.'),
            )
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    return [
      for (final f in files)
        if (read(f) case final r when r.isNotEmpty) r,
    ];
  }

  static final _id = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9._-]{0,99}$');

  /// A record's file name: refuses an id that could leave the folder.
  static String recordName(String id) {
    if (!_id.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'not a valid record id');
    }
    return '$id.json';
  }
}
