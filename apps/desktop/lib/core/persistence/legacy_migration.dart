import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../log.dart';

/// The application id used before `io.github.prateekthakur272.mlstudio`.
const legacyApplicationId = 'dev.mlstudio.mlStudioDesktop';

/// Brings data over from the folder of a previous application id, once.
///
/// The platform keeps app data in a folder named after the application id, so
/// changing the id would otherwise make existing projects and settings
/// vanish. The old folder is only read, never changed or deleted. Runs only
/// when the new folder has no database yet. Returns whether it migrated.
Future<bool> migrateLegacyData(
  Directory support, {
  String legacyId = legacyApplicationId,
  LogStore? log,
}) async {
  final legacy = Directory(p.join(p.dirname(support.path), legacyId));
  final oldDatabase = File(p.join(legacy.path, 'metadata.db'));
  final newDatabase = File(p.join(support.path, 'metadata.db'));
  if (legacy.path == support.path ||
      !oldDatabase.existsSync() ||
      newDatabase.existsSync()) {
    return false;
  }
  try {
    support.createSync(recursive: true);
    sqfliteFfiInit();
    // A snapshot made by SQLite itself is consistent even while the old
    // version of the app is still running and writing to its database.
    final source = await databaseFactoryFfi.openDatabase(
      oldDatabase.path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    try {
      final target = newDatabase.path.replaceAll("'", "''");
      await source.execute("VACUUM INTO '$target'");
    } finally {
      await source.close();
    }
    for (final entity in legacy.listSync()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      // The database was handled above; its journal files are not needed.
      if (name.startsWith('metadata.db') || name.endsWith('.tmp')) continue;
      entity.copySync(p.join(support.path, name));
    }
    final logs = Directory(p.join(legacy.path, 'logs'));
    if (logs.existsSync()) {
      final target = Directory(p.join(support.path, 'logs'))
        ..createSync(recursive: true);
      for (final file in logs.listSync().whereType<File>()) {
        file.copySync(p.join(target.path, p.basename(file.path)));
      }
    }
    log?.record(
      'info',
      'migration',
      'LEGACY_DATA_MIGRATED',
      'copied data from the previous application folder',
    );
    return true;
  } on Object catch (error) {
    // Never block startup. Remove a half-written database so the next launch
    // tries again instead of treating it as complete.
    if (newDatabase.existsSync()) newDatabase.deleteSync();
    log?.record('error', 'migration', 'LEGACY_MIGRATION_FAILED', '$error');
    return false;
  }
}
