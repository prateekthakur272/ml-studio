import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/database.dart';
import 'package:ml_studio_desktop/core/persistence/legacy_migration.dart';
import 'package:ml_studio_desktop/core/persistence/sqlite_repositories.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory legacy;
  late Directory support;
  setUp(() {
    root = Directory.systemTemp.createTempSync('mls-migrate');
    legacy = Directory(p.join(root.path, legacyApplicationId))..createSync();
    support = Directory(
      p.join(root.path, 'io.github.prateekthakur272.mlstudio'),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> seedLegacy() async {
    final db = await openMetadataDatabase(p.join(legacy.path, 'metadata.db'));
    final project = Directory(p.join(root.path, 'work'))..createSync();
    await SqliteProjectRepository(db)
        .create(name: 'Kept', rootPath: project.path);
    await db.close();
    File(p.join(legacy.path, 'settings.json')).writeAsStringSync('{"a":1}');
    File(p.join(legacy.path, 'state.json')).writeAsStringSync('{"b":2}');
    File(p.join(legacy.path, 'settings.json.tmp')).writeAsStringSync('half');
    Directory(p.join(legacy.path, 'logs')).createSync();
    File(p.join(legacy.path, 'logs', 'app.log')).writeAsStringSync('old log');
  }

  test(
    'copies projects and settings, and leaves the old folder untouched',
    () async {
      await seedLegacy();
      final before = legacy.listSync(recursive: true).length;
      final log = LogStore();

      expect(await migrateLegacyData(support, log: log), isTrue);

      final db = await openMetadataDatabase(
        p.join(support.path, 'metadata.db'),
      );
      final projects = await SqliteProjectRepository(db).list();
      await db.close();
      expect(projects.single.name, 'Kept');
      expect(
        File(p.join(support.path, 'settings.json')).readAsStringSync(),
        '{"a":1}',
      );
      expect(File(p.join(support.path, 'state.json')).existsSync(), isTrue);
      expect(
        File(p.join(support.path, 'logs', 'app.log')).readAsStringSync(),
        'old log',
      );
      expect(
        File(p.join(support.path, 'settings.json.tmp')).existsSync(),
        isFalse,
      );
      expect(legacy.listSync(recursive: true).length, before);
      expect(log.lines.any((l) => l.contains('LEGACY_DATA_MIGRATED')), isTrue);
    },
  );

  test('does nothing when there is no old data', () async {
    legacy.deleteSync(recursive: true);
    expect(await migrateLegacyData(support), isFalse);
    expect(support.existsSync(), isFalse);
  });

  test('never overwrites data that already exists in the new folder', () async {
    await seedLegacy();
    support.createSync(recursive: true);
    final db = await openMetadataDatabase(p.join(support.path, 'metadata.db'));
    await db.close();
    File(p.join(support.path, 'settings.json')).writeAsStringSync('new');

    expect(await migrateLegacyData(support), isFalse);
    expect(
      File(p.join(support.path, 'settings.json')).readAsStringSync(),
      'new',
    );
  });

  test('a corrupt old database fails safely and can be retried', () async {
    File(p.join(legacy.path, 'metadata.db')).writeAsStringSync('not sqlite');
    final log = LogStore();
    expect(await migrateLegacyData(support, log: log), isFalse);
    expect(File(p.join(support.path, 'metadata.db')).existsSync(), isFalse);
    expect(log.lines.any((l) => l.contains('LEGACY_MIGRATION_FAILED')), isTrue);
  });
}
