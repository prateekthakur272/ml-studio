import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/persistence/database.dart';
import 'package:ml_studio_desktop/core/persistence/project_folder.dart';
import 'package:ml_studio_desktop/core/persistence/sqlite_repositories.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late Database db;
  Future<Database> open() => openMetadataDatabase('${directory.path}/m.db');

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('mlsdb');
    db = await open();
  });
  tearDown(() async {
    await db.close();
    directory.deleteSync(recursive: true);
  });

  TaskRecord task(TaskStatus status, {String? projectId}) => TaskRecord(
    id: 't-${status.name}',
    projectId: projectId,
    taskType: 'x',
    status: status,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test('projects survive reopening the database', () async {
    final created = await SqliteProjectRepository(db)
        .create(name: ' Demo ', rootPath: directory.path);
    await db.close();
    db = await open();
    final stored = (await SqliteProjectRepository(db).list()).single;
    expect(stored.id, created.id);
    expect(stored.name, 'Demo');
    expect(stored.createdAt.isUtc, isTrue);
  });

  test('rejects blank names, missing and duplicate folders', () async {
    final repository = SqliteProjectRepository(db);
    final invalid = throwsA(isA<AppError>());
    await expectLater(
      repository.create(name: ' ', rootPath: directory.path),
      invalid,
    );
    await expectLater(
      repository.create(name: 'a', rootPath: '${directory.path}/none'),
      invalid,
    );
    await repository.create(name: 'a', rootPath: directory.path);
    await expectLater(
      repository.create(name: 'a', rootPath: directory.path),
      invalid,
    );
  });

  test(
    'creates a mandatory project subfolder with config and properties',
    () async {
      final repository = SqliteProjectRepository(db);
      final created = await repository.create(
        name: 'Vision: Demo/v1',
        rootPath: directory.path,
      );
      expect(created.rootPath, '${directory.path}/Vision- Demo-v1');
      expect(Directory(created.rootPath).existsSync(), isTrue);
      expect(
        File(ProjectFolder.manifestPath(created.rootPath)).existsSync(),
        isTrue,
      );
      expect(
        File(ProjectFolder.configPath(created.rootPath)).existsSync(),
        isTrue,
      );
      expect(
        Directory(ProjectFolder.artifactsPath(created.rootPath)).existsSync(),
        isTrue,
      );

      await ProjectFolder.saveSettings(
        created,
        description: 'Image classifier workspace',
        defaultFormat: 'onnx',
        defaultImportMode: 'copy',
        showWarnings: false,
        autoFitOnOpen: true,
      );
      final cfg = ProjectFolder.readSync(created.rootPath);
      expect(cfg.description, 'Image classifier workspace');
      expect(cfg.defaultImportMode, 'copy');
      expect(cfg.showWarnings, isFalse);

      File('${directory.path}/conflict').writeAsStringSync('x');
      await expectLater(
        repository.create(name: 'conflict', rootPath: directory.path),
        throwsA(isA<AppError>()),
      );
    },
  );

  test('deleting removes metadata but not files', () async {
    final repository = SqliteProjectRepository(db);
    final project = await repository.create(
      name: 'a',
      rootPath: directory.path,
    );
    final file = File('${project.rootPath}/model.bin')..writeAsStringSync('x');
    final tasks = SqliteTaskRepository(db);
    await tasks.save(task(TaskStatus.completed, projectId: project.id));
    await repository.delete(project.id);
    expect(await repository.list(), isEmpty);
    expect(await tasks.recent(), isEmpty);
    expect(file.existsSync(), isTrue);
    expect(
      File(ProjectFolder.manifestPath(project.rootPath)).existsSync(),
      isTrue,
    );
  });

  test('foreign keys are enforced', () async {
    await expectLater(
      SqliteTaskRepository(db)
          .save(task(TaskStatus.running, projectId: 'missing')),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('unfinished tasks are interrupted on startup', () async {
    final tasks = SqliteTaskRepository(db);
    await tasks.save(task(TaskStatus.running));
    await tasks.save(task(TaskStatus.completed));
    expect(await tasks.interruptUnfinished(), 1);
    final statuses = {for (final t in await tasks.recent()) t.id: t.status};
    expect(statuses['t-running'], TaskStatus.interrupted);
    expect(statuses['t-completed'], TaskStatus.completed);
  });

  test('refuses a database from a newer release', () async {
    await db.execute('PRAGMA user_version = ${schemaVersion + 1}');
    await db.close();
    await expectLater(open(), throwsA(anything));
    db = await databaseFactoryFfi.openDatabase('${directory.path}/m.db');
  });
}
