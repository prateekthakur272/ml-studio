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
  SqliteProjectRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _db;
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
  Future<void> delete(String id) async {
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

class SqliteTaskRepository implements TaskRepository {
  SqliteTaskRepository(this._db);

  final Database _db;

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
    await _db.transaction((txn) async {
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
  Future<List<TaskRecord>> recent({int limit = 50}) async {
    final rows = await _db.query(
      'tasks',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return [
      for (final row in rows)
        TaskRecord(
          id: row['id']! as String,
          projectId: row['project_id'] as String?,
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
  Future<int> interruptUnfinished() {
    final unfinished = TaskStatus.values.where((s) => !s.isTerminal).toList();
    return _db.update(
      'tasks',
      {
        'status': TaskStatus.interrupted.name,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'status IN (${List.filled(unfinished.length, '?').join(',')})',
      whereArgs: [for (final status in unfinished) status.name],
    );
  }
}

class SqliteArtifactRepository implements ArtifactRepository {
  SqliteArtifactRepository(this._db);

  final Database _db;

  @override
  Future<void> add(Artifact artifact, ModelRecord model) async {
    // One transaction, so an artifact never exists without its model.
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'artifacts',
        where: 'project_id = ? AND uri = ?',
        whereArgs: [artifact.projectId, artifact.uri],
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
  Future<List<(Artifact, ModelRecord)>> list(String projectId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT a.*, m.id AS model_id, m.name, m.framework, m.framework_version,
             m.support_level, m.metadata_json
      FROM artifacts a JOIN models m ON m.artifact_id = a.id
      WHERE a.project_id = ? ORDER BY a.created_at, a.display_name''',
      [projectId],
    );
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
  Future<void> remove(String artifactId) async {
    await _db.delete('artifacts', where: 'id = ?', whereArgs: [artifactId]);
  }
}
