import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'project_app_files.dart';

/// The version of what a project's folder holds, shown in the project's details.
const schemaVersion = 6;

var _lastStamp = 0;

/// The name of a new record (a task, a training, an evaluation): when it was made, to the microsecond and never the
/// same twice, so it reads as what it is and sorts by time. `20261230-172405-123456`.
String newId() {
  var micros = DateTime.now().toUtc().microsecondsSinceEpoch;
  if (micros <= _lastStamp) micros = _lastStamp + 1;
  _lastStamp = micros;
  final t = DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
      '-${two(t.hour)}${two(t.minute)}${two(t.second)}'
      '-${(micros % 1000000).toString().padLeft(6, '0')}';
}

AppError _invalid(String message, {String component = 'projects'}) => AppError(
  ErrorCode.invalidRequest,
  message,
  component: component,
  recoverable: true,
);

DateTime _time(Object? text) => DateTime.parse(text! as String).toUtc();
String _iso(DateTime time) => time.toUtc().toIso8601String();

/// Where a listed project's folder is.
typedef RootOf = Future<String> Function(String projectId);

/// A call to the host (`HostClient.call`), so tests can answer it.
typedef HostCall = Future<Object?> Function(
  String command, [
  Map<String, Object?> args,
]);

/// The projects, as the host keeps them (`crates/studio-host`): the app's list is the host's list, a project's id is made
/// by the host from its folder's path, and nothing is written into a project's folder to say what it is. The app keeps no
/// list of its own.
class HostProjectRepository implements ProjectRepository {
  HostProjectRepository(this._host);

  final HostCall _host;
  final _roots = <String, String>{};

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

  Project _project(Object? json) {
    final m = (json! as Map).cast<String, Object?>();
    DateTime ms(Object? v) => DateTime.fromMillisecondsSinceEpoch(
      (v as num?)?.toInt() ?? 0,
      isUtc: true,
    );
    final project = Project(
      id: m['id']! as String,
      name: m['name']! as String,
      rootPath: m['rootPath']! as String,
      createdAt: ms(m['createdAt']),
      updatedAt: ms(m['lastOpenedAt'] ?? m['createdAt']),
      schemaVersion: schemaVersion,
    );
    _roots[project.id] = project.rootPath;
    return project;
  }

  Future<T> _on<T>(Future<T> Function() go) async {
    try {
      return await go();
    } on Object catch (error) {
      throw appErrorOf(error, component: 'projects');
    }
  }

  /// The folder of a listed project.
  Future<String> rootOf(String id) async {
    final known = _roots[id];
    if (known != null) return known;
    await list();
    final root = _roots[id];
    if (root == null) throw _invalid('The project no longer exists.');
    return root;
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
    return await _on(
      () async => _project(
        await _host('create_project', {'name': trimmed, 'location': rootPath}),
      ),
    );
  }

  @override
  Future<Project> register(String rootPath) => _on(
    () async => _project(await _host('open_project', {'rootPath': rootPath})),
  );

  @override
  Future<List<Project>> list() => _on(
    () async => [
      for (final m in (await _host('list_projects')) as List) _project(m),
    ],
  );

  @override
  Future<Project> open(String id) => _on(
    () async =>
        _project(await _host('open_project', {'rootPath': await rootOf(id)})),
  );

  @override
  Future<Project> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw _invalid('Enter a project name of 1 to 120 characters.');
    }
    return await _on(
      () async =>
          _project(await _host('rename_project', {'id': id, 'name': trimmed})),
    );
  }

  @override
  Future<void> delete(String id) => _on(() async {
    final root = await rootOf(id);
    await _host('remove_project', {'id': id});
    ProjectAppFiles.forget(root);
    _roots.remove(id);
  });
}

/// The app's own bookkeeping of one kind (tasks, evaluations, training runs): one JSON file per item in the app's folder
/// for the project, or for work that belongs to no project, in the app's own folder.
class _AppRecords {
  _AppRecords(this._rootOf, this.kind);

  final RootOf _rootOf;
  final String kind;

  Future<Directory> dir(String? projectId) async {
    if (projectId == null) {
      return Directory(
        p.join(ProjectAppFiles.dirOf('').parent.path, '_none', kind),
      );
    }
    return Directory(
      p.join(ProjectAppFiles.dirOf(await _rootOf(projectId)).path, kind),
    );
  }

  Future<File> file(String? projectId, String id) async =>
      File(p.join((await dir(projectId)).path, ProjectAppFiles.recordName(id)));

  Future<List<Map<String, Object?>>> all(String? projectId) async =>
      ProjectAppFiles.readAll(await dir(projectId));

  Future<void> remove(String? projectId, String id) async {
    final f = await file(projectId, id);
    if (f.existsSync()) f.deleteSync();
  }
}

class FileTaskRepository implements TaskRepository {
  FileTaskRepository(RootOf rootOf) : _records = _AppRecords(rootOf, 'tasks');

  final _AppRecords _records;

  @override
  Future<void> save(TaskRecord task) async {
    final error = task.errorJson;
    if (error != null) jsonDecode(error); // reject malformed JSON
    ProjectAppFiles.write(await _records.file(task.projectId, task.id), {
      'version': 1,
      'id': task.id,
      'taskType': task.taskType,
      'status': task.status.name,
      'workerId': task.workerId,
      'createdAt': _iso(task.createdAt),
      'updatedAt': _iso(task.updatedAt),
      'error': error == null ? null : jsonDecode(error),
    });
  }

  Future<List<TaskRecord>> _all(String? projectId) async => [
    for (final r in await _records.all(projectId))
      TaskRecord(
        id: r['id']! as String,
        projectId: projectId,
        taskType: r['taskType']! as String,
        status: TaskStatus.values.byName(r['status']! as String),
        workerId: r['workerId'] as String?,
        createdAt: _time(r['createdAt']),
        updatedAt: _time(r['updatedAt']),
        errorJson: r['error'] == null ? null : jsonEncode(r['error']),
        progress: r['status'] == TaskStatus.completed.name ? 1 : 0,
      ),
  ];

  @override
  Future<List<TaskRecord>> recent({String? projectId, int limit = 50}) async {
    final all = await _all(projectId)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return all.take(limit).toList();
  }

  @override
  Future<int> interruptUnfinished({String? projectId}) async {
    var count = 0;
    for (final task in await _all(projectId)) {
      if (task.status.isTerminal) continue;
      await save(
        TaskRecord(
          id: task.id,
          projectId: projectId,
          taskType: task.taskType,
          status: TaskStatus.interrupted,
          workerId: task.workerId,
          createdAt: task.createdAt,
          updatedAt: DateTime.now().toUtc(),
          errorJson: task.errorJson,
          progress: task.progress,
        ),
      );
      count++;
    }
    return count;
  }
}

/// The models of a project are the files its `projectspec.json` lists (`artifacts.models`, `artifacts.weights`), which are in
/// its `artifacts/` folder. The host keeps the lists and the files in step (`artifact_*`); nothing else is recorded. What the
/// list shows about each (its format, how many nodes it has, how well it is supported) is read from the file by [inspect]
/// and remembered while the app runs.
class SpecArtifactRepository implements ArtifactRepository {
  SpecArtifactRepository(this._host, this._rootOf, this._inspect);

  final HostCall _host;
  final RootOf _rootOf;
  final Future<ArtifactInspection> Function(String path) _inspect;
  final _seen = <String, ArtifactInspection>{};

  /// A model is identified by its path from the project's folder (`artifacts/models/net.onnx`), which is already unique.
  String _idOf(String rel) => rel.replaceAll('\\', '/');

  String _stamp(String path) {
    final stat = File(path).statSync();
    return '$path|${stat.size}|${stat.modified.microsecondsSinceEpoch}';
  }

  Future<List<Map<String, Object?>>> _entries(String projectId) async {
    final list = (await _host('artifact_list', {'projectId': projectId}) as Map)
        .cast<String, Object?>();
    return [
      for (final key in ['models', 'weights'])
        for (final e in list[key]! as List) (e as Map).cast<String, Object?>(),
    ];
  }

  Future<ArtifactInspection?> _read(String path) async {
    final key = _stamp(path);
    final known = _seen[key];
    if (known != null) return known;
    try {
      return _seen[key] = await _inspect(path);
    } on Object {
      return null;
    }
  }

  Future<T> _on<T>(Future<T> Function() go) async {
    try {
      return await go();
    } on Object catch (error) {
      throw appErrorOf(error, component: 'models');
    }
  }

  @override
  Future<void> add(Artifact artifact, ModelRecord model) => _on(() async {
    final root = await _rootOf(artifact.projectId);
    final path = Uri.parse(artifact.uri).toFilePath();
    if (!p.isWithin(root, path)) {
      throw _invalid(
        'A model is kept in the project\'s artifacts folder; copy it there first.',
        component: 'models',
      );
    }
    final rel = p.relative(path, from: root).replaceAll('\\', '/');
    await _host('artifact_add', {
      'projectId': artifact.projectId,
      'kind': artifact.artifactKind == 'weights_only' ? 'weights' : 'models',
      'path': rel,
    });
    // What the import just found out is remembered, so the list does not read the file again.
    _seen[_stamp(path)] = ArtifactInspection(
      format: artifact.format,
      artifactKind: artifact.artifactKind,
      modelName: model.name,
      framework: model.framework,
      frameworkVersion: model.frameworkVersion,
      supportLevel: model.supportLevel,
      warnings: model.warnings,
      sizeBytes: artifact.sizeBytes,
      nodeCount: model.nodeCount,
    );
  });

  @override
  Future<List<(Artifact, ModelRecord)>> list(String projectId) => _on(() async {
    final root = await _rootOf(projectId);
    final out = <(Artifact, ModelRecord)>[];
    for (final e in await _entries(projectId)) {
      final rel = e['path']! as String;
      final path = p.join(root, rel);
      final exists = e['exists'] == true;
      final found = exists ? await _read(path) : null;
      final id = _idOf(rel);
      final extension = p.extension(path).replaceFirst('.', '').toLowerCase();
      final created = DateTime.fromMillisecondsSinceEpoch(
        (e['modifiedAt'] as num?)?.toInt() ?? 0,
        isUtc: true,
      );
      out.add((
        Artifact(
          id: id,
          projectId: projectId,
          displayName: e['name']! as String,
          uri: File(path).uri.toString(),
          format: found?.format ?? extension,
          artifactKind:
              found?.artifactKind ??
              (e['kind'] == 'weights' ? 'weights_only' : 'complete'),
          sizeBytes: (e['sizeBytes'] as num?)?.toInt() ?? 0,
          createdAt: created,
          availabilityStatus: exists ? 'available' : 'missing',
        ),
        ModelRecord(
          id: id,
          projectId: projectId,
          artifactId: id,
          name: found?.modelName ?? p.basenameWithoutExtension(path),
          framework: found?.framework,
          frameworkVersion: found?.frameworkVersion,
          supportLevel: found?.supportLevel ?? 'unknown',
          warnings:
              found?.warnings ??
              [
                exists
                    ? 'This file could not be read.'
                    : 'This file is missing.',
              ],
          nodeCount: found?.nodeCount ?? 0,
          createdAt: created,
        ),
      ));
    }
    out.sort((a, b) {
      final byTime = a.$1.createdAt.compareTo(b.$1.createdAt);
      return byTime != 0
          ? byTime
          : a.$1.displayName.compareTo(b.$1.displayName);
    });
    return out;
  });

  Future<String?> _relOf(String projectId, String artifactId) async {
    for (final e in await _entries(projectId)) {
      if (_idOf(e['path']! as String) == artifactId) {
        return e['path']! as String;
      }
    }
    return null;
  }

  /// Renames the model's file (it keeps its extension when the new name has none); the host changes its entry.
  @override
  Future<void> rename(
    String projectId,
    String artifactId,
    String displayName,
  ) => _on(() async {
    final rel = await _relOf(projectId, artifactId);
    if (rel == null) return;
    await _host('artifact_rename', {
      'projectId': projectId,
      'path': rel,
      'name': displayName,
    });
  });

  /// Deletes the model's file from the project and its entry: the project's copy is the model.
  @override
  Future<void> remove(String projectId, String artifactId) => _on(() async {
    final rel = await _relOf(projectId, artifactId);
    if (rel == null) return;
    await _host('artifact_delete', {'projectId': projectId, 'path': rel});
  });
}

/// The datasets of a project are its mounts (`mounts.datasets` in `projectspec.json`, kept by the host): a name and where the data is. What
/// the list shows about each (its format, size, classes) is read from the data by the host and remembered while the app
/// runs; the split a person chose for a dataset is the app's own note, in its folder for the project.
class MountDatasetRepository implements DatasetRepository {
  MountDatasetRepository(this._host, this._rootOf);

  final HostCall _host;
  final RootOf _rootOf;
  final _described = <String, DatasetDescription>{};
  final _first = <String, DateTime>{};

  Future<File> _splits(String projectId) async =>
      ProjectAppFiles.file(await _rootOf(projectId), 'dataset_splits.json');

  Future<List<Map<String, Object?>>> _mounts(String projectId) async => [
    for (final m
        in (await _host('dataset_mounts', {'projectId': projectId})) as List)
      (m as Map).cast<String, Object?>(),
  ];

  /// Where the mount called [name] is, if the project has one by that name (for records that kept only the name).
  Future<String?> pathOfName(String projectId, String name) async {
    for (final m in await _mounts(projectId)) {
      if (m['name'] == name) return m['path']! as String;
    }
    return null;
  }

  @override
  Future<void> save(Dataset d) async {
    final mounts = await _mounts(d.projectId);
    final path = p.normalize(d.path);
    final same = mounts.where((m) => m['path'] == path).toList();
    String name;
    if (same.isNotEmpty) {
      // The path identifies the dataset: saving it again changes nothing but what the app notes about it.
      name = same.first['name']! as String;
    } else {
      final made = (await _host('dataset_mount', {
        'projectId': d.projectId,
        'path': path,
        'name': null,
      }) as Map).cast<String, Object?>();
      name = made['name']! as String;
    }
    final file = await _splits(d.projectId);
    final splits = ProjectAppFiles.read(file);
    if (d.splitJson == null) {
      splits.remove(name);
    } else {
      splits[name] = jsonDecode(d.splitJson!);
    }
    ProjectAppFiles.write(file, splits);
  }

  @override
  Future<List<Dataset>> list(String projectId) async {
    final splits = ProjectAppFiles.read(await _splits(projectId));
    final out = <Dataset>[];
    for (final m in await _mounts(projectId)) {
      final name = m['name']! as String;
      final path = m['path']! as String;
      DatasetDescription? found = _described[path];
      if (found == null && m['exists'] == true) {
        try {
          found = _described[path] = descriptionFromHost(
            await _host('dataset_describe', {
              'projectId': projectId,
              'path': path,
              'options': '',
              'refresh': false,
            }),
          );
        } on Object {
          found = null;
        }
      }
      out.add(
        Dataset(
          // A dataset is identified by its path, which is already unique.
          id: path,
          projectId: projectId,
          name: name,
          path: path,
          format: found?.format ?? 'unknown',
          task: found?.task ?? 'unknown',
          sampleCount: found?.sampleCount ?? 0,
          classCount: found?.classes.length ?? 0,
          fingerprint: found?.fingerprint ?? '',
          splitJson: splits[name] == null ? null : jsonEncode(splits[name]),
          createdAt: _first.putIfAbsent(name, () => DateTime.now().toUtc()),
        ),
      );
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  @override
  Future<void> remove(String projectId, String datasetId) async {
    for (final d in await list(projectId)) {
      if (d.id != datasetId) continue;
      await _host('dataset_unmount', {'projectId': projectId, 'name': d.name});
      final file = await _splits(projectId);
      final splits = ProjectAppFiles.read(file)..remove(d.name);
      ProjectAppFiles.write(file, splits);
    }
  }
}

/// Where a project's dataset called a name is, to give a record written by an earlier build the path that now names
/// its dataset.
typedef DatasetPathOf = Future<String?> Function(String projectId, String name);

final _legacyDatasetId = RegExp(r'^d-[0-9a-f]{16}$');

Future<String> _datasetIdOf(
  DatasetPathOf? pathOf,
  String projectId,
  String id,
  String name,
) async {
  if (!_legacyDatasetId.hasMatch(id) || pathOf == null) return id;
  return await pathOf(projectId, name) ?? id;
}

class FileEvaluationRepository implements EvaluationRepository {
  FileEvaluationRepository(RootOf rootOf, [this._pathOf])
    : _records = _AppRecords(rootOf, 'evaluations');

  final _AppRecords _records;
  final DatasetPathOf? _pathOf;

  @override
  Future<void> save(EvaluationRun r) async {
    ProjectAppFiles.write(await _records.file(r.projectId, r.id), {
      'version': 1,
      'id': r.id,
      'modelName': r.modelName,
      'datasetId': r.datasetId,
      'datasetName': r.datasetName,
      'task': r.task,
      'split': r.split,
      'status': r.status,
      'resultPath': r.resultPath,
      'metrics': r.metricsJson == null ? null : jsonDecode(r.metricsJson!),
      'error': r.error,
      'createdAt': _iso(r.createdAt),
    });
  }

  @override
  Future<List<EvaluationRun>> list(String projectId) async {
    final out = [
      for (final r in await _records.all(projectId))
        EvaluationRun(
          id: r['id']! as String,
          projectId: projectId,
          modelName: r['modelName']! as String,
          datasetId: await _datasetIdOf(
            _pathOf,
            projectId,
            r['datasetId']! as String,
            r['datasetName']! as String,
          ),
          datasetName: r['datasetName']! as String,
          task: r['task']! as String,
          split: r['split']! as String,
          status: r['status']! as String,
          resultPath: r['resultPath']! as String,
          metricsJson: r['metrics'] == null ? null : jsonEncode(r['metrics']),
          error: r['error'] as String?,
          createdAt: _time(r['createdAt']),
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  @override
  Future<void> remove(String projectId, String runId) =>
      _records.remove(projectId, runId);
}

class FileTrainingRepository implements TrainingRepository {
  FileTrainingRepository(RootOf rootOf, [this._pathOf])
    : _records = _AppRecords(rootOf, 'training');

  final _AppRecords _records;
  final DatasetPathOf? _pathOf;

  @override
  Future<void> save(TrainingRun r) async {
    ProjectAppFiles.write(await _records.file(r.projectId, r.id), {
      'version': 1,
      'id': r.id,
      'name': r.name,
      'architecture': r.architecture,
      'datasetId': r.datasetId,
      'datasetName': r.datasetName,
      'status': r.status,
      'runDir': r.runDir,
      'config': jsonDecode(r.configJson),
      'epochs': r.epochs,
      'bestEpoch': r.bestEpoch,
      'bestValAcc': r.bestValAcc,
      'modelName': r.modelName,
      'error': r.error,
      'createdAt': _iso(r.createdAt),
    });
  }

  @override
  Future<List<TrainingRun>> list(String projectId) async {
    final out = [
      for (final r in await _records.all(projectId))
        TrainingRun(
          id: r['id']! as String,
          projectId: projectId,
          name: r['name']! as String,
          architecture: r['architecture']! as String,
          datasetId: await _datasetIdOf(
            _pathOf,
            projectId,
            r['datasetId']! as String,
            r['datasetName']! as String,
          ),
          datasetName: r['datasetName']! as String,
          status: r['status']! as String,
          runDir: r['runDir']! as String,
          configJson: jsonEncode(r['config']),
          epochs: r['epochs']! as int,
          bestEpoch: r['bestEpoch'] as int?,
          bestValAcc: (r['bestValAcc'] as num?)?.toDouble(),
          modelName: r['modelName'] as String?,
          error: r['error'] as String?,
          createdAt: _time(r['createdAt']),
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  @override
  Future<void> remove(String projectId, String runId) =>
      _records.remove(projectId, runId);
}
