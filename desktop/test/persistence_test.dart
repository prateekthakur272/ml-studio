import 'dart:convert';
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

  test('a project folder the database lost is registered again', () async {
    final first = await SqliteProjectRepository(db)
        .create(name: 'Vision', rootPath: directory.path);
    final fresh = Directory.systemTemp.createTempSync('mlsdb2');
    addTearDown(() => fresh.deleteSync(recursive: true));
    final other = await openMetadataDatabase('${fresh.path}/m.db');
    addTearDown(other.close);
    final repository = SqliteProjectRepository(other);

    final registered = await repository.register(first.rootPath);
    expect((registered.id, registered.name), (first.id, 'Vision'));
    // Again, and from a database that already has that id elsewhere.
    expect((await repository.register(first.rootPath)).id, first.id);
    final copy = Directory('${directory.path}/Copy')..createSync();
    await Directory('${copy.path}/.mlstudio').create();
    File(ProjectFolder.manifestPath(copy.path)).writeAsStringSync(
      File(ProjectFolder.manifestPath(first.rootPath)).readAsStringSync(),
    );
    final copied = await repository.register(copy.path);
    expect(copied.id, isNot(first.id));
    expect((await repository.list()).length, 2);

    final broken = Directory('${directory.path}/Broken')..createSync();
    await Directory('${broken.path}/.mlstudio').create();
    File(ProjectFolder.manifestPath(broken.path)).writeAsStringSync('nope');
    expect(repository.register(broken.path), throwsA(isA<AppError>()));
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

  test('deleting forgets the project but keeps its files and data', () async {
    final databases = ProjectDatabases(db);
    final repository = SqliteProjectRepository(db, databases: databases);
    final project = await repository.create(
      name: 'a',
      rootPath: directory.path,
    );
    final file = File('${project.rootPath}/model.bin')..writeAsStringSync('x');
    final tasks = SqliteTaskRepository(databases);
    await tasks.save(task(TaskStatus.completed, projectId: project.id));
    await repository.delete(project.id);
    expect(await repository.list(), isEmpty);
    expect(file.existsSync(), isTrue);
    expect(
      File(ProjectFolder.manifestPath(project.rootPath)).existsSync(),
      isTrue,
    );
    // Opening the folder again brings its data back, from the folder alone.
    final again = await repository.register(project.rootPath);
    final back = await tasks.recent(projectId: again.id);
    expect(back.single.id, 't-completed');
  });

  test('a project keeps its data in its own folder', () async {
    final databases = ProjectDatabases(db);
    final repository = SqliteProjectRepository(db, databases: databases);
    final project = await repository.create(
      name: 'Vision',
      rootPath: directory.path,
    );
    final datasets = SqliteDatasetRepository(databases);
    await datasets.save(
      Dataset(
        id: 'd',
        projectId: project.id,
        name: 'pets',
        path: '/data/pets',
        format: 'folders',
        task: 'classification',
        sampleCount: 2,
        classCount: 2,
        fingerprint: 'f',
        createdAt: DateTime.utc(2026),
      ),
    );
    expect(
      File('${project.rootPath}/.mlstudio/project.db').existsSync(),
      isTrue,
    );
    await databases.close();

    // A brand new app database, as after losing the app's data.
    final fresh = Directory.systemTemp.createTempSync('mlsdb3');
    addTearDown(() => fresh.deleteSync(recursive: true));
    final other = await openMetadataDatabase('${fresh.path}/m.db');
    addTearDown(other.close);
    final otherDatabases = ProjectDatabases(other);
    final registered = await SqliteProjectRepository(
      other,
      databases: otherDatabases,
    ).register(project.rootPath);
    final found = await SqliteDatasetRepository(otherDatabases)
        .list(registered.id);
    expect(found.single.name, 'pets');
    expect(found.single.projectId, registered.id);
    await otherDatabases.close();
  });

  test(
    'data an older version kept in the app database moves to the project',
    () async {
      final repository = SqliteProjectRepository(db);
      final project = await repository.create(
        name: 'Old',
        rootPath: directory.path,
      );
      // How the app stored a task before projects had their own database.
      await db.insert('tasks', {
        'id': 'old-task',
        'project_id': project.id,
        'task_type': 'x',
        'status': 'completed',
        'created_at': 1,
        'updated_at': 1,
      });
      final databases = ProjectDatabases(db);
      final tasks = SqliteTaskRepository(databases);
      expect((await tasks.recent(projectId: project.id)).single.id, 'old-task');
      expect(await db.query('tasks'), isEmpty);
      await databases.close();
    },
  );

  test('a project is renamed in the database and in its own file', () async {
    final repository = SqliteProjectRepository(db);
    final created = await repository.create(
      name: 'Vision',
      rootPath: directory.path,
    );
    final renamed = await repository.rename(created.id, '  Pets  ');
    expect(renamed.name, 'Pets');
    expect(renamed.rootPath, created.rootPath); // the folder keeps its name
    expect((await repository.list()).single.name, 'Pets');
    final manifest = jsonDecode(
      File(ProjectFolder.manifestPath(created.rootPath)).readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(manifest['name'], 'Pets');
    expect(manifest['id'], created.id); // the rest is as it was
    expect(manifest['paths'], isNotNull);

    // Opening the folder again, from the file, keeps the new name.
    await repository.delete(created.id);
    expect((await repository.register(created.rootPath)).name, 'Pets');

    for (final bad in ['', '   ', 'x' * 121]) {
      await expectLater(
        repository.rename((await repository.list()).single.id, bad),
        throwsA(isA<AppError>()),
        reason: '"$bad"',
      );
    }
    await expectLater(
      repository.rename('missing', 'Name'),
      throwsA(isA<AppError>()),
    );
  });

  test('a model keeps its file and takes a new name', () async {
    final project = await SqliteProjectRepository(db)
        .create(name: 'M', rootPath: directory.path);
    final databases = ProjectDatabases(db);
    final artifacts = SqliteArtifactRepository(databases);
    final model = File('${directory.path}/net.onnx')..writeAsBytesSync([1]);
    await artifacts.add(
      Artifact(
        id: 'a1',
        projectId: project.id,
        displayName: 'net.onnx',
        uri: model.uri.toString(),
        format: 'onnx',
        artifactKind: 'complete',
        sizeBytes: 1,
        createdAt: DateTime.utc(2026),
        availabilityStatus: 'available',
      ),
      ModelRecord(
        id: 'm1',
        projectId: project.id,
        artifactId: 'a1',
        name: 'net',
        supportLevel: 'full',
        warnings: const [],
        nodeCount: 3,
        createdAt: DateTime.utc(2026),
      ),
    );
    await artifacts.rename(project.id, 'a1', 'Pets classifier v2');
    final (found, record) = (await artifacts.list(project.id)).single;
    expect(found.displayName, 'Pets classifier v2');
    expect(found.uri, model.uri.toString());
    expect(record.nodeCount, 3);
    expect(model.existsSync(), isTrue);
    await databases.close();
  });

  test('training runs are kept in the project and survive reopening', () async {
    final project = await SqliteProjectRepository(db)
        .create(name: 'T', rootPath: directory.path);
    var databases = ProjectDatabases(db);
    await SqliteTrainingRepository(databases).save(
      TrainingRun(
        id: 'r1',
        projectId: project.id,
        name: 'pets-net',
        architecture: 'resnet18',
        datasetId: 'd',
        datasetName: 'pets',
        status: 'completed',
        runDir: '${directory.path}/runs/train-r1',
        configJson: '{"epochs": 3}',
        epochs: 3,
        bestEpoch: 2,
        bestValAcc: 0.875,
        modelName: 'pets-net.onnx',
        createdAt: DateTime.utc(2026, 2),
      ),
    );
    await databases.close();
    databases = ProjectDatabases(db);
    final found = (await SqliteTrainingRepository(databases).list(project.id))
        .single;
    expect(found.name, 'pets-net');
    expect(found.bestValAcc, 0.875);
    expect(found.bestEpoch, 2);
    expect(found.modelName, 'pets-net.onnx');
    expect(found.configJson, '{"epochs": 3}');
    await SqliteTrainingRepository(databases).remove(project.id, 'r1');
    expect(await SqliteTrainingRepository(databases).list(project.id), isEmpty);
    await databases.close();
  });

  test('unfinished tasks are interrupted when first loaded', () async {
    final databases = ProjectDatabases(db);
    final tasks = SqliteTaskRepository(databases);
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
