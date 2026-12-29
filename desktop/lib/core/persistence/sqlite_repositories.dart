import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database.dart';
import 'project_folder.dart';

String newId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

DateTime _time(Object? millis) =>
    DateTime.fromMillisecondsSinceEpoch(millis! as int, isUtc: true);

AppError _invalid(String message) => AppError(
  ErrorCode.invalidRequest,
  message,
  component: 'projects',
  recoverable: true,
);

class SqliteProjectRepository implements ProjectRepository {
  SqliteProjectRepository(
    this._db, {
    DateTime Function()? clock,
    this.databases,
  }) : _clock = clock ?? DateTime.now;

  final Database _db;

  /// Told when a project is removed, so it can close that project's database.
  final ProjectDatabases? databases;
  final DateTime Function() _clock;

  static String sanitizeSubfolderName(String name) {
    final cleaned = name
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^\.+|\.+$'), '')
        .trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      throw _invalid('Enter a valid folder name for the project subfolder.');
    }
    return cleaned;
  }

  @override
  Future<Project> create({
    required String name,
    required String rootPath,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw _invalid('Enter a project name of 1 to 120 characters.');
    }
    if (!p.isAbsolute(rootPath) || !await Directory(rootPath).exists()) {
      throw _invalid('Choose an existing parent folder for the project.');
    }
    final subfolder = sanitizeSubfolderName(trimmed);
    final root = p.normalize(p.join(rootPath, subfolder));
    final type = FileSystemEntity.typeSync(root);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.directory) {
      throw _invalid(
        'A file named "$subfolder" already exists in the chosen folder.',
      );
    }
    final existing = await _db.query(
      'projects',
      where: 'root_path = ?',
      whereArgs: [root],
    );
    if (existing.isNotEmpty) {
      throw _invalid('A project already uses this folder.');
    }
    if (await File(ProjectFolder.manifestPath(root)).exists()) {
      throw _invalid(
        'A project folder "$subfolder" already exists in the chosen directory.',
      );
    }
    final now = _clock().toUtc().millisecondsSinceEpoch;
    final row = {
      'id': newId(),
      'name': trimmed,
      'root_path': root,
      'created_at': now,
      'updated_at': now,
      'last_opened_at': now,
      'schema_version': schemaVersion,
    };
    final project = _project(row);
    await ProjectFolder.scaffold(project);
    // The check and insert share a transaction.
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'projects',
        where: 'root_path = ?',
        whereArgs: [root],
      );
      if (existing.isNotEmpty) {
        throw _invalid('A project already uses this folder.');
      }
      await txn.insert('projects', row);
    });
    return project;
  }

  @override
  Future<Project> register(String rootPath) async {
    final root = p.normalize(rootPath);
    Map<String, Object?> manifest;
    try {
      final decoded = jsonDecode(
        await File(ProjectFolder.manifestPath(root)).readAsString(),
      );
      if (decoded is! Map<String, Object?>) throw const FormatException();
      manifest = decoded;
    } on Object {
      throw _invalid('The project file in this folder cannot be read.');
    }
    final name = (manifest['name'] as String?)?.trim();
    if (name == null || name.isEmpty || name.length > 120) {
      throw _invalid('The project file in this folder has no valid name.');
    }
    DateTime? when(Object? text) =>
        text is String ? DateTime.tryParse(text)?.toUtc() : null;
    final now = _clock().toUtc();
    final created = when(manifest['createdAt']) ?? now;
    return _db.transaction((txn) async {
      final byPath = await txn.query(
        'projects',
        where: 'root_path = ?',
        whereArgs: [root],
      );
      if (byPath.isNotEmpty) return _project(byPath.single);
      // A copy of a project keeps its id; the copy gets its own.
      final wanted = manifest['id'];
      final taken =
          wanted is! String ||
          wanted.isEmpty ||
          (await txn.query(
            'projects',
            where: 'id = ?',
            whereArgs: [wanted],
          )).isNotEmpty;
      final row = {
        'id': taken ? newId() : wanted,
        'name': name,
        'root_path': root,
        'created_at': created.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
        'last_opened_at': now.millisecondsSinceEpoch,
        'schema_version': schemaVersion,
      };
      await txn.insert('projects', row);
      return _project(row);
    });
  }

  @override
  Future<List<Project>> list() async {
    final rows = await _db.query(
      'projects',
      orderBy: 'last_opened_at DESC, name',
    );
    return rows.map(_project).toList();
  }

  @override
  Future<Project> open(String id) async {
    await _db.update(
      'projects',
      {'last_opened_at': _clock().toUtc().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    final rows = await _db.query('projects', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw _invalid('The project no longer exists.');
    return _project(rows.single);
  }

  @override
  Future<Project> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw _invalid('Enter a project name of 1 to 120 characters.');
    }
    final rows = await _db.query('projects', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw _invalid('The project no longer exists.');
    final now = _clock().toUtc().millisecondsSinceEpoch;
    await _db.update(
      'projects',
      {'name': trimmed, 'updated_at': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    final project = _project({
      ...rows.single,
      'name': trimmed,
      'updated_at': now,
    });
    // The folder's own file carries the name too, so a project opened from
    // its folder later keeps it. A folder that cannot be written only means
    // that; the rename itself stands.
    await ProjectFolder.rename(project.rootPath, trimmed, _clock);
    return project;
  }

  @override
  Future<void> delete(String id) async {
    // Only the app's note of the project goes; its own database stays in its
    // folder, so opening the folder again brings everything back.
    await databases?.release(id);
    await _db.delete('projects', where: 'id = ?', whereArgs: [id]);
  }

  Project _project(Map<String, Object?> row) => Project(
    id: row['id']! as String,
    name: row['name']! as String,
    rootPath: row['root_path']! as String,
    createdAt: _time(row['created_at']),
    updatedAt: _time(row['updated_at']),
    schemaVersion: row['schema_version']! as int,
  );
}

/// The databases inside project folders, opened when first needed.
class ProjectDatabases {
  ProjectDatabases(this.app, {this.databaseFactory});

  /// The app's own database, which still holds work not tied to a project.
  final Database app;
  final DatabaseFactory? databaseFactory;
  final _open = <String, Future<Database>>{};

  static const _legacyTables = [
    'artifacts',
    'models',
    'tasks',
    'datasets',
    'evaluations',
  ];

  Future<Database> forProject(String projectId) =>
      _open[projectId] ??= _openProject(projectId).catchError((Object e) {
        _open.remove(projectId);
        throw e;
      });

  Future<Database> _openProject(String projectId) async {
    final rows = await app.query(
      'projects',
      columns: ['root_path'],
      where: 'id = ?',
      whereArgs: [projectId],
    );
    if (rows.isEmpty) throw _invalid('The project no longer exists.');
    final root = rows.single['root_path']! as String;
    if (!Directory(root).existsSync()) {
      throw _invalid('The project folder "${p.basename(root)}" was not found.');
    }
    final directory = Directory(ProjectFolder.configDirPath(root));
    await directory.create(recursive: true);
    final path = p.join(directory.path, 'project.db');
    final fresh = !File(path).existsSync();
    final db = await openProjectDatabase(path, factory: databaseFactory);
    if (fresh) await _moveLegacyRows(projectId, db);
    return db;
  }

  /// Earlier versions kept a project's data in the app's database. Move it
  /// into the project's own, once.
  Future<void> _moveLegacyRows(String projectId, Database db) async {
    try {
      for (final table in _legacyTables) {
        final rows = await app.query(
          table,
          where: 'project_id = ?',
          whereArgs: [projectId],
        );
        if (rows.isEmpty) continue;
        await db.transaction((txn) async {
          for (final row in rows) {
            await txn.insert(
              table,
              row,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        });
        await app.delete(
          table,
          where: 'project_id = ?',
          whereArgs: [projectId],
        );
      }
    } on DatabaseException {
      // Leave what could not be moved where it is; nothing is lost.
    }
  }

  Future<void> release(String projectId) async {
    final open = _open.remove(projectId);
    if (open != null) await (await open).close();
  }

  Future<void> close() async {
    for (final id in [..._open.keys]) {
      await release(id);
    }
  }
}

class SqliteTaskRepository implements TaskRepository {
  SqliteTaskRepository(this._dbs);

  final ProjectDatabases _dbs;

  Future<Database> _of(String? projectId) =>
      projectId == null ? Future.value(_dbs.app) : _dbs.forProject(projectId);

  @override
  Future<void> save(TaskRecord task) async {
    final error = task.errorJson;
    if (error != null) jsonDecode(error); // reject malformed JSON
    final row = {
      'id': task.id,
      'project_id': task.projectId,
      'task_type': task.taskType,
      'status': task.status.name,
      'worker_id': task.workerId,
      'created_at': task.createdAt.toUtc().millisecondsSinceEpoch,
      'updated_at': task.updatedAt.toUtc().millisecondsSinceEpoch,
      'error_json': error,
    };
    final db = await _of(task.projectId);
    await db.transaction((txn) async {
      final updated = await txn.update(
        'tasks',
        row,
        where: 'id = ?',
        whereArgs: [task.id],
      );
      if (updated == 0) await txn.insert('tasks', row);
    });
  }

  @override
  Future<List<TaskRecord>> recent({String? projectId, int limit = 50}) async {
    final db = await _of(projectId);
    final rows = await db.query(
      'tasks',
      // The app's database may still hold tasks of projects not moved yet.
      where: projectId == null ? 'project_id IS NULL' : null,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return [
      for (final row in rows)
        TaskRecord(
          id: row['id']! as String,
          projectId: projectId,
          taskType: row['task_type']! as String,
          status: TaskStatus.values.byName(row['status']! as String),
          workerId: row['worker_id'] as String?,
          createdAt: _time(row['created_at']),
          updatedAt: _time(row['updated_at']),
          errorJson: row['error_json'] as String?,
          progress: row['status'] == TaskStatus.completed.name ? 1 : 0,
        ),
    ];
  }

  @override
  Future<int> interruptUnfinished({String? projectId}) async {
    final unfinished = TaskStatus.values.where((s) => !s.isTerminal).toList();
    final db = await _of(projectId);
    return db.update(
      'tasks',
      {
        'status': TaskStatus.interrupted.name,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where:
          '${projectId == null ? 'project_id IS NULL AND ' : ''}'
          'status IN (${List.filled(unfinished.length, '?').join(',')})',
      whereArgs: [for (final status in unfinished) status.name],
    );
  }
}

class SqliteArtifactRepository implements ArtifactRepository {
  SqliteArtifactRepository(this._dbs);

  final ProjectDatabases _dbs;

  @override
  Future<void> add(Artifact artifact, ModelRecord model) async {
    final db = await _dbs.forProject(artifact.projectId);
    // One transaction, so an artifact never exists without its model.
    await db.transaction((txn) async {
      final existing = await txn.query(
        'artifacts',
        where: 'uri = ?',
        whereArgs: [artifact.uri],
      );
      if (existing.isNotEmpty) {
        throw _invalid('This file is already in the project.');
      }
      await txn.insert('artifacts', {
        'id': artifact.id,
        'project_id': artifact.projectId,
        'display_name': artifact.displayName,
        'uri': artifact.uri,
        'format': artifact.format,
        'artifact_kind': artifact.artifactKind,
        'size_bytes': artifact.sizeBytes,
        'checksum': artifact.checksum,
        'created_at': artifact.createdAt.toUtc().millisecondsSinceEpoch,
        'availability_status': artifact.availabilityStatus,
      });
      await txn.insert('models', {
        'id': model.id,
        'project_id': model.projectId,
        'artifact_id': model.artifactId,
        'name': model.name,
        'framework': model.framework,
        'framework_version': model.frameworkVersion,
        'support_level': model.supportLevel,
        'metadata_json': jsonEncode({
          'warnings': model.warnings,
          'node_count': model.nodeCount,
        }),
        'created_at': model.createdAt.toUtc().millisecondsSinceEpoch,
      });
    });
  }

  @override
  Future<void> rename(
    String projectId,
    String artifactId,
    String displayName,
  ) async {
    final db = await _dbs.forProject(projectId);
    await db.update(
      'artifacts',
      {'display_name': displayName},
      where: 'id = ?',
      whereArgs: [artifactId],
    );
  }

  @override
  Future<List<(Artifact, ModelRecord)>> list(String projectId) async {
    final db = await _dbs.forProject(projectId);
    final rows = await db.rawQuery('''
      SELECT a.*, m.id AS model_id, m.name, m.framework, m.framework_version,
             m.support_level, m.metadata_json
      FROM artifacts a JOIN models m ON m.artifact_id = a.id
      ORDER BY a.created_at, a.display_name''');
    final result = <(Artifact, ModelRecord)>[];
    for (final row in rows) {
      final uri = row['uri']! as String;
      final metadata =
          jsonDecode(row['metadata_json']! as String) as Map<String, dynamic>;
      final exists = await File.fromUri(Uri.parse(uri)).exists();
      result.add((
        Artifact(
          id: row['id']! as String,
          projectId: projectId,
          displayName: row['display_name']! as String,
          uri: uri,
          format: row['format']! as String,
          artifactKind: row['artifact_kind']! as String,
          sizeBytes: row['size_bytes']! as int,
          createdAt: _time(row['created_at']),
          availabilityStatus: exists ? 'available' : 'missing',
        ),
        ModelRecord(
          id: row['model_id']! as String,
          projectId: projectId,
          artifactId: row['id']! as String,
          name: row['name']! as String,
          framework: row['framework'] as String?,
          frameworkVersion: row['framework_version'] as String?,
          supportLevel: row['support_level']! as String,
          warnings: (metadata['warnings'] as List).cast<String>(),
          nodeCount: metadata['node_count'] as int,
          createdAt: _time(row['created_at']),
        ),
      ));
    }
    return result;
  }

  @override
  Future<void> remove(String projectId, String artifactId) async {
    final db = await _dbs.forProject(projectId);
    await db.delete('artifacts', where: 'id = ?', whereArgs: [artifactId]);
  }
}

class SqliteDatasetRepository implements DatasetRepository {
  SqliteDatasetRepository(this._dbs);

  final ProjectDatabases _dbs;

  @override
  Future<void> save(Dataset d) async {
    final db = await _dbs.forProject(d.projectId);
    await db.transaction((txn) async {
      final taken = await txn.query(
        'datasets',
        columns: ['id'],
        where: 'path = ? AND id != ?',
        whereArgs: [d.path, d.id],
      );
      if (taken.isNotEmpty) {
        throw AppError(
          ErrorCode.invalidRequest,
          'This dataset is already in the project.',
          component: 'datasets',
        );
      }
      final row = {
        'id': d.id,
        'project_id': d.projectId,
        'name': d.name,
        'path': d.path,
        'format': d.format,
        'task': d.task,
        'sample_count': d.sampleCount,
        'class_count': d.classCount,
        'fingerprint': d.fingerprint,
        'split_json': d.splitJson,
        'created_at': d.createdAt.millisecondsSinceEpoch,
      };
      final updated = await txn.update(
        'datasets',
        row,
        where: 'id = ?',
        whereArgs: [d.id],
      );
      if (updated == 0) await txn.insert('datasets', row);
    });
  }

  @override
  Future<List<Dataset>> list(String projectId) async {
    final db = await _dbs.forProject(projectId);
    final rows = await db.query('datasets', orderBy: 'created_at');
    return [
      for (final r in rows)
        Dataset(
          id: r['id'] as String,
          projectId: projectId,
          name: r['name'] as String,
          path: r['path'] as String,
          format: r['format'] as String,
          task: r['task'] as String,
          sampleCount: r['sample_count'] as int,
          classCount: r['class_count'] as int,
          fingerprint: r['fingerprint'] as String,
          splitJson: r['split_json'] as String?,
          createdAt: _time(r['created_at']),
        ),
    ];
  }

  @override
  Future<void> remove(String projectId, String datasetId) async {
    final db = await _dbs.forProject(projectId);
    await db.delete('datasets', where: 'id = ?', whereArgs: [datasetId]);
  }
}

class SqliteEvaluationRepository implements EvaluationRepository {
  SqliteEvaluationRepository(this._dbs);

  final ProjectDatabases _dbs;

  @override
  Future<void> save(EvaluationRun r) async {
    final db = await _dbs.forProject(r.projectId);
    await db.insert('evaluations', {
      'id': r.id,
      'project_id': r.projectId,
      'model_name': r.modelName,
      'dataset_id': r.datasetId,
      'dataset_name': r.datasetName,
      'task': r.task,
      'split': r.split,
      'status': r.status,
      'result_path': r.resultPath,
      'metrics_json': r.metricsJson,
      'error': r.error,
      'created_at': r.createdAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<EvaluationRun>> list(String projectId) async {
    final db = await _dbs.forProject(projectId);
    final rows = await db.query('evaluations', orderBy: 'created_at DESC');
    return [
      for (final r in rows)
        EvaluationRun(
          id: r['id'] as String,
          projectId: projectId,
          modelName: r['model_name'] as String,
          datasetId: r['dataset_id'] as String,
          datasetName: r['dataset_name'] as String,
          task: r['task'] as String,
          split: r['split'] as String,
          status: r['status'] as String,
          resultPath: r['result_path'] as String,
          metricsJson: r['metrics_json'] as String?,
          error: r['error'] as String?,
          createdAt: _time(r['created_at']),
        ),
    ];
  }

  @override
  Future<void> remove(String projectId, String runId) async {
    final db = await _dbs.forProject(projectId);
    await db.delete('evaluations', where: 'id = ?', whereArgs: [runId]);
  }
}

class SqliteTrainingRepository implements TrainingRepository {
  SqliteTrainingRepository(this._dbs);

  final ProjectDatabases _dbs;

  @override
  Future<void> save(TrainingRun r) async {
    final db = await _dbs.forProject(r.projectId);
    await db.insert('training_runs', {
      'id': r.id,
      'project_id': r.projectId,
      'name': r.name,
      'architecture': r.architecture,
      'dataset_id': r.datasetId,
      'dataset_name': r.datasetName,
      'status': r.status,
      'run_dir': r.runDir,
      'config_json': r.configJson,
      'epochs': r.epochs,
      'best_epoch': r.bestEpoch,
      'best_val_acc': r.bestValAcc,
      'model_name': r.modelName,
      'error': r.error,
      'created_at': r.createdAt.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<List<TrainingRun>> list(String projectId) async {
    final db = await _dbs.forProject(projectId);
    final rows = await db.query('training_runs', orderBy: 'created_at DESC');
    return [
      for (final r in rows)
        TrainingRun(
          id: r['id'] as String,
          projectId: projectId,
          name: r['name'] as String,
          architecture: r['architecture'] as String,
          datasetId: r['dataset_id'] as String,
          datasetName: r['dataset_name'] as String,
          status: r['status'] as String,
          runDir: r['run_dir'] as String,
          configJson: r['config_json'] as String,
          epochs: r['epochs'] as int,
          bestEpoch: r['best_epoch'] as int?,
          bestValAcc: (r['best_val_acc'] as num?)?.toDouble(),
          modelName: r['model_name'] as String?,
          error: r['error'] as String?,
          createdAt: _time(r['created_at']),
        ),
    ];
  }

  @override
  Future<void> remove(String projectId, String runId) async {
    final db = await _dbs.forProject(projectId);
    await db.delete('training_runs', where: 'id = ?', whereArgs: [runId]);
  }
}
