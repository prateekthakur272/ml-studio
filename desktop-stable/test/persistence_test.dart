import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/persistence/file_repositories.dart';
import 'package:ml_studio_desktop/core/persistence/project_app_files.dart';
import 'package:ml_studio_desktop/core/persistence/project_folder.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

/// A host that answers the way the real one does for the calls the app's repositories make.
class FakeHost {
  final projects = <Map<String, Object?>>[];
  final mounts = <String, List<Map<String, Object?>>>{};
  final calls = <String>[];
  int described = 0;
  final artifacts =
      <String, List<Map<String, String>>>{}; // project id -> [{path, kind}]

  Future<Object?> call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async {
    calls.add(command);
    switch (command) {
      case 'create_project':
        final root = p.join(
          args['location']! as String,
          args['name']! as String,
        );
        Directory(root).createSync(recursive: true);
        File(
          p.join(root, 'projectspec.json'),
        ).writeAsStringSync(jsonEncode({'version': 1, 'name': args['name']}));
        return _add(root, args['name']! as String);
      case 'list_projects':
        return [...projects];
      case 'open_project':
        final root = args['rootPath']! as String;
        return projects.firstWhere(
          (m) => m['rootPath'] == root,
          orElse: () => _add(root, p.basename(root)),
        );
      case 'rename_project':
        final m = projects.firstWhere((m) => m['id'] == args['id']);
        m['name'] = args['name'];
        return m;
      case 'remove_project':
        projects.removeWhere((m) => m['id'] == args['id']);
        return null;
      case 'artifact_list':
        final root = _root('${args['projectId']}');
        Map<String, Object?> entry(Map<String, String> e) {
          final file = File(p.join(root, e['path']!));
          final stat = file.existsSync() ? file.statSync() : null;
          return {
            'path': e['path'],
            'kind': e['kind'],
            'name': p.basename(e['path']!),
            'exists': stat != null,
            'sizeBytes': stat?.size ?? 0,
            'modifiedAt': stat?.modified.millisecondsSinceEpoch ?? 0,
          };
        }

        final all = artifacts['${args['projectId']}'] ?? [];
        return {
          'models': [
            for (final e in all)
              if (e['kind'] == 'models') entry(e),
          ],
          'weights': [
            for (final e in all)
              if (e['kind'] == 'weights') entry(e),
          ],
          'unlisted': <Object?>[],
        };
      case 'artifact_add':
        final root = _root('${args['projectId']}');
        final rel = '${args['path']}';
        if (!File(p.join(root, rel)).existsSync()) {
          throw StateError('That file is not in the project.');
        }
        final list = artifacts.putIfAbsent('${args['projectId']}', () => []);
        list.removeWhere((e) => e['path'] == rel);
        list.add({'path': rel, 'kind': '${args['kind']}'});
        return null;
      case 'artifact_rename':
        final root = _root('${args['projectId']}');
        final rel = '${args['path']}';
        var name = '${args['name']}';
        if (p.extension(name).isEmpty) name += p.extension(rel);
        final to = p.join(p.dirname(rel), name);
        File(p.join(root, rel)).renameSync(p.join(root, to));
        for (final e in artifacts['${args['projectId']}']!) {
          if (e['path'] == rel) e['path'] = to;
        }
        return null;
      case 'artifact_delete':
        final root = _root('${args['projectId']}');
        final rel = '${args['path']}';
        final file = File(p.join(root, rel));
        if (file.existsSync()) file.deleteSync();
        artifacts['${args['projectId']}']?.removeWhere((e) => e['path'] == rel);
        return null;
      case 'dataset_mounts':
        return [...?mounts[args['projectId']]];
      case 'dataset_mount':
        final list = mounts.putIfAbsent('${args['projectId']}', () => []);
        final path = args['path']! as String;
        final made = {
          'name': args['name'] ?? p.basename(path),
          'path': path,
          'source': 'mounted',
          'exists': true,
        };
        list.add(made);
        return made;
      case 'dataset_unmount':
        mounts['${args['projectId']}']!.removeWhere(
          (m) => m['name'] == args['name'],
        );
        return null;
      case 'dataset_describe':
        described++;
        return {
          'format': 'folders',
          'task': 'classification',
          'sampleCount': 12,
          'classes': ['cat', 'dog'],
          'fingerprint': 'fp',
        };
    }
    throw StateError('unexpected host call: $command');
  }

  String _root(String id) =>
      projects.firstWhere((m) => m['id'] == id)['rootPath']! as String;

  Map<String, Object?> _add(String root, String name) {
    final m = <String, Object?>{
      'id': 'p-${projects.length}',
      'name': name,
      'rootPath': root,
      'createdAt': 1000,
      'lastOpenedAt': 2000,
    };
    projects.add(m);
    return m;
  }
}

void main() {
  late Directory directory;
  late Directory app;
  late FakeHost host;
  late HostProjectRepository repository;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mlsfiles');
    app = Directory('${directory.path}/app')..createSync();
    ProjectAppFiles.configure(app);
    host = FakeHost();
    repository = HostProjectRepository(host.call);
  });
  tearDown(() => directory.deleteSync(recursive: true));

  Future<Project> makeProject(String name) =>
      repository.create(name: name, rootPath: directory.path);

  TaskRecord task(TaskStatus status, {String? projectId}) => TaskRecord(
    id: 't-${status.name}',
    projectId: projectId,
    taskType: 'x',
    status: status,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test(
    'the projects are the host\'s, and nothing is written into a project',
    () async {
      final created = await makeProject(' Demo ');
      expect(created.name, 'Demo');
      expect(created.id, 'p-0');
      expect((await repository.list()).single.rootPath, created.rootPath);
      expect(await repository.rootOf(created.id), created.rootPath);
      final renamed = await repository.rename(created.id, '  Pets ');
      expect(renamed.name, 'Pets');
      await expectLater(
        repository.rename(created.id, ' '),
        throwsA(isA<AppError>()),
      );
      await expectLater(
        repository.create(name: '', rootPath: directory.path),
        throwsA(isA<AppError>()),
      );
      // The app adds nothing to the folder: its files are the project's own.
      expect(
        Directory(created.rootPath).listSync().map((e) => p.basename(e.path)),
        ['projectspec.json'],
      );
    },
  );

  test(
    'deleting forgets the project and what the app kept for it, not its files',
    () async {
      final project = await makeProject('a');
      final tasks = FileTaskRepository(repository.rootOf);
      await tasks.save(task(TaskStatus.completed, projectId: project.id));
      expect(ProjectAppFiles.dirOf(project.rootPath).existsSync(), isTrue);
      await repository.delete(project.id);
      expect(await repository.list(), isEmpty);
      expect(ProjectAppFiles.dirOf(project.rootPath).existsSync(), isFalse);
      expect(
        File(p.join(project.rootPath, 'projectspec.json')).existsSync(),
        isTrue,
      );
    },
  );

  test('a project\'s preferences are in its project file and are written by the host', () async {
    final project = await makeProject('Prefs');
    expect(ProjectFolder.readSync(project.rootPath).defaultFormat, 'onnx');
    File(p.join(project.rootPath, 'projectspec.json')).writeAsStringSync(
      jsonEncode({
        'version': 1,
        'name': 'Prefs',
        'description': 'Image classifier',
        'python': {'version': '3.11'},
        'preferences': {
          'default_format': 'safetensors',
          'show_warnings': false,
          'copy_external_data': true,
        },
      }),
    );
    final cfg = ProjectFolder.readSync(project.rootPath);
    expect(cfg.description, 'Image classifier');
    expect(cfg.pythonVersion, '3.11');
    expect(cfg.defaultFormat, 'safetensors');
    expect(
      (cfg.showWarnings, cfg.autoFitOnOpen, cfg.copyExternalData),
      (false, true, true),
    );

    Map<String, Object?>? sent;
    ProjectFolder.writer = (id, preferences) async {
      expect(id, project.id);
      sent = preferences;
    };
    addTearDown(() => ProjectFolder.writer = null);
    await ProjectFolder.saveSettings(
      project,
      description: ' New ',
      defaultFormat: 'onnx',
      showWarnings: true,
      autoFitOnOpen: false,
    );
    expect(sent, {
      'description': 'New',
      'pythonVersion': '3.11',
      'defaultFormat': 'onnx',
      'showWarnings': true,
      'autoFitOnOpen': false,
      'copyExternalData': true,
    });
    // A file that cannot be read gives the defaults and never an error.
    File(p.join(project.rootPath, 'projectspec.json'))
        .writeAsStringSync('{ nope');
    expect(ProjectFolder.readSync(project.rootPath).defaultFormat, 'onnx');
    expect(ProjectFolder.isProject(project.rootPath), isTrue);
  });

  test(
    'the models of a project are the files its project file lists in artifacts',
    () async {
      final project = await makeProject('M');
      final models = Directory(p.join(project.rootPath, 'artifacts', 'models'))
        ..createSync(recursive: true);
      Directory(p.join(project.rootPath, 'artifacts', 'weights'))
          .createSync(recursive: true);
      File(p.join(models.path, 'net.onnx')).writeAsBytesSync([1, 2, 3]);
      File(p.join(models.path, 'notes.txt')).writeAsStringSync('not listed');
      File(p.join(project.rootPath, 'artifacts', 'weights', 'w.safetensors'))
          .writeAsBytesSync([9]);
      var inspected = 0;
      final artifacts = SpecArtifactRepository(host.call, repository.rootOf, (
        path,
      ) async {
        inspected++;
        return ArtifactInspection(
          format: p.extension(path).substring(1),
          artifactKind: path.contains('weights') ? 'weights_only' : 'complete',
          modelName: p.basenameWithoutExtension(path),
          framework: 'onnx',
          frameworkVersion: '1',
          supportLevel: 'full',
          warnings: const [],
          sizeBytes: 3,
          nodeCount: 7,
        );
      });
      Artifact artifact(String rel, String kind) => Artifact(
        id: 'x',
        projectId: project.id,
        displayName: p.basename(rel),
        uri: File(p.join(project.rootPath, rel)).uri.toString(),
        format: p.extension(rel).substring(1),
        artifactKind: kind,
        sizeBytes: 3,
        createdAt: DateTime.utc(2026),
        availabilityStatus: 'available',
      );
      ModelRecord record(String name) => ModelRecord(
        id: 'm',
        projectId: project.id,
        artifactId: 'x',
        name: name,
        supportLevel: 'full',
        warnings: const [],
        nodeCount: 7,
        createdAt: DateTime.utc(2026),
      );
      // Nothing is a model of the project until the project file lists it.
      expect(await artifacts.list(project.id), isEmpty);
      await artifacts.add(
        artifact('artifacts/models/net.onnx', 'complete'),
        record('net'),
      );
      await artifacts.add(
        artifact('artifacts/weights/w.safetensors', 'weights_only'),
        record('w'),
      );
      final found = await artifacts.list(project.id);
      expect(found.map((e) => e.$1.displayName), ['net.onnx', 'w.safetensors']);
      final net = found.firstWhere((e) => e.$1.displayName == 'net.onnx');
      expect((net.$2.nodeCount, net.$2.supportLevel), (7, 'full'));
      // A model is identified by its path from the project, which is already unique.
      expect(net.$1.id, 'artifacts/models/net.onnx');
      expect(net.$2.artifactId, net.$1.id);
      expect(found.map((e) => e.$1.id), [
        'artifacts/models/net.onnx',
        'artifacts/weights/w.safetensors',
      ]);
      expect(
        found
            .firstWhere((e) => e.$1.displayName == 'w.safetensors')
            .$1
            .artifactKind,
        'weights_only',
      );
      // What the import found out is remembered, and so is what a later listing reads: the files are not read again.
      await artifacts.list(project.id);
      expect(inspected, 0);
      // A file that cannot be inspected is still listed, and says so.
      final failing = SpecArtifactRepository(
        host.call,
        repository.rootOf,
        (_) async => throw StateError('no'),
      );
      File(p.join(models.path, 'broken.onnx')).writeAsBytesSync([0]);
      await failing.add(
        artifact('artifacts/models/broken.onnx', 'complete'),
        record('broken'),
      );
      final listed = await failing.list(project.id);
      expect(
        listed.firstWhere((e) => e.$1.displayName == 'net.onnx').$2.warnings,
        isNotEmpty,
        reason: 'this repository has not seen net.onnx, and cannot read it',
      );
      // A listed file that is gone is shown as missing.
      File(p.join(models.path, 'broken.onnx')).deleteSync();
      expect(
        (await artifacts.list(project.id))
            .firstWhere((e) => e.$1.displayName == 'broken.onnx')
            .$1
            .availabilityStatus,
        'missing',
      );

      await artifacts.rename(project.id, net.$1.id, 'Pets classifier v2');
      expect(
        File(p.join(models.path, 'Pets classifier v2.onnx')).existsSync(),
        isTrue,
      );
      expect(File(p.join(models.path, 'net.onnx')).existsSync(), isFalse);
      final renamed = (await artifacts.list(project.id))
          .firstWhere((e) => e.$1.displayName == 'Pets classifier v2.onnx');
      await artifacts.remove(project.id, renamed.$1.id);
      expect(
        File(p.join(models.path, 'Pets classifier v2.onnx')).existsSync(),
        isFalse,
      );
      // Only a file inside the project is a model of the project.
      final outside = File(p.join(directory.path, 'outside.onnx'))
        ..writeAsBytesSync([1]);
      await expectLater(
        artifacts.add(
          Artifact(
            id: 'a',
            projectId: project.id,
            displayName: 'outside.onnx',
            uri: outside.uri.toString(),
            format: 'onnx',
            artifactKind: 'complete',
            sizeBytes: 1,
            createdAt: DateTime.utc(2026),
            availabilityStatus: 'available',
          ),
          record('outside'),
        ),
        throwsA(isA<AppError>()),
      );
    },
  );

  test('the datasets of a project are its mounts, and the split is the app\'s note', () async {
    final project = await makeProject('D');
    final datasets = MountDatasetRepository(host.call, repository.rootOf);
    Dataset make(String name, String path, {String? split}) => Dataset(
      id: 'x-$name',
      projectId: project.id,
      name: name,
      path: path,
      format: 'folders',
      task: 'classification',
      sampleCount: 1,
      classCount: 1,
      fingerprint: 'f',
      splitJson: split,
      createdAt: DateTime.utc(2026),
    );
    await datasets.save(make('pets', '/data/pets'));
    var listed = await datasets.list(project.id);
    expect(listed.single.name, 'pets');
    expect(
      (
        listed.single.sampleCount,
        listed.single.classCount,
        listed.single.format,
      ),
      (12, 2, 'folders'),
    );
    // Described once and remembered while the app runs.
    await datasets.list(project.id);
    expect(host.described, 1);
    // The path is what identifies a dataset: the same path under another name is that same dataset, not a second one.
    await datasets.save(make('again', '/data/pets'));
    listed = await datasets.list(project.id);
    expect(listed, hasLength(1));
    expect(listed.single.id, '/data/pets', reason: 'a dataset is its path');
    // A split chosen for it is kept in the app's folder, not in the project.
    await datasets.save(make('pets', '/data/pets', split: '{"train":0.8}'));
    listed = await datasets.list(project.id);
    expect(jsonDecode(listed.single.splitJson!), {'train': 0.8});
    expect(
      Directory(project.rootPath).listSync().map((e) => p.basename(e.path)),
      ['projectspec.json'],
    );
    await datasets.remove(project.id, listed.single.id);
    expect(await datasets.list(project.id), isEmpty);
  });

  test('a record is named by when it was made, never by chance', () {
    final a = newId();
    final b = newId();
    expect(a, matches(RegExp(r'^\d{8}-\d{6}-\d{6}$')));
    expect(a.compareTo(b), lessThan(0), reason: 'later ones sort later');
    expect({for (var i = 0; i < 2000; i++) newId()}, hasLength(2000));
  });

  test(
    'a record from before datasets were named by path is given the path',
    () async {
      final project = await makeProject('L');
      final mounted = MountDatasetRepository(host.call, repository.rootOf);
      await mounted.save(
        Dataset(
          id: '/data/pets',
          projectId: project.id,
          name: 'pets',
          path: '/data/pets',
          format: 'folders',
          task: 'classification',
          sampleCount: 1,
          classCount: 1,
          fingerprint: 'f',
          createdAt: DateTime.utc(2026),
        ),
      );
      final repo = FileEvaluationRepository(
        repository.rootOf,
        mounted.pathOfName,
      );
      EvaluationRun run(String id, String datasetId, String datasetName) =>
          EvaluationRun(
            id: id,
            projectId: project.id,
            modelName: 'net',
            datasetId: datasetId,
            datasetName: datasetName,
            task: 'classification',
            split: 'val',
            status: 'completed',
            resultPath: '/r.json',
            createdAt: DateTime.utc(2026),
          );
      // As an earlier build wrote it: a hash of the name.
      await repo.save(run('old', 'd-0123456789abcdef', 'pets'));
      await repo.save(run('gone', 'd-fedcba9876543210', 'deleted-dataset'));
      await repo.save(run('new', '/data/pets', 'pets'));
      final listed = {for (final r in await repo.list(project.id)) r.id: r};
      expect(listed['old']!.datasetId, '/data/pets');
      expect(
        listed['gone']!.datasetId,
        'd-fedcba9876543210',
        reason: 'a dataset that is no longer mounted keeps what it had',
      );
      expect(listed['new']!.datasetId, '/data/pets');
    },
  );

  test(
    'tasks, evaluations and training runs are kept by the app, one file each',
    () async {
      final project = await makeProject('T');
      final tasks = FileTaskRepository(repository.rootOf);
      await tasks.save(task(TaskStatus.running, projectId: project.id));
      await tasks.save(task(TaskStatus.completed, projectId: project.id));
      await tasks.save(task(TaskStatus.running));
      expect(await tasks.interruptUnfinished(projectId: project.id), 1);
      expect(await tasks.interruptUnfinished(), 1);
      final statuses = {
        for (final t in await tasks.recent(projectId: project.id))
          t.id: t.status,
      };
      expect(statuses['t-running'], TaskStatus.interrupted);
      expect(statuses['t-completed'], TaskStatus.completed);

      final training = FileTrainingRepository(repository.rootOf);
      await training.save(
        TrainingRun(
          id: 'r1',
          projectId: project.id,
          name: 'pets-net',
          architecture: 'resnet18',
          datasetId: 'd',
          datasetName: 'pets',
          status: 'completed',
          runDir: '${project.rootPath}/runs/r1',
          configJson: '{"epochs": 3}',
          epochs: 3,
          bestEpoch: 2,
          bestValAcc: 0.875,
          modelName: 'pets-net.onnx',
          createdAt: DateTime.utc(2026, 2),
        ),
      );
      final found = (await FileTrainingRepository(
        repository.rootOf,
      ).list(project.id)).single;
      expect(
        (found.name, found.bestValAcc, found.bestEpoch),
        ('pets-net', 0.875, 2),
      );
      expect(jsonDecode(found.configJson), {'epochs': 3});
      await training.remove(project.id, 'r1');
      expect(await training.list(project.id), isEmpty);

      final evaluations = FileEvaluationRepository(repository.rootOf);
      EvaluationRun eval(String id, int day) => EvaluationRun(
        id: id,
        projectId: project.id,
        modelName: 'net',
        datasetId: 'd',
        datasetName: 'pets',
        task: 'classification',
        split: 'val',
        status: 'completed',
        resultPath: '/r/$id.json',
        metricsJson: '{"acc": 0.9}',
        createdAt: DateTime.utc(2026, 1, day),
      );
      await evaluations.save(eval('e1', 1));
      await evaluations.save(eval('e2', 2));
      expect((await evaluations.list(project.id)).map((e) => e.id), [
        'e2',
        'e1',
      ]);
      await evaluations.remove(project.id, 'e1');
      expect((await evaluations.list(project.id)).single.id, 'e2');
      // A damaged record is skipped, and an id cannot leave its folder.
      File(
        p.join(
          ProjectAppFiles.dirOf(project.rootPath).path,
          'evaluations',
          'bad.json',
        ),
      ).writeAsStringSync('{ nope');
      expect((await evaluations.list(project.id)).length, 1);
      await expectLater(
        tasks.save(
          TaskRecord(
            id: '../escape',
            taskType: 'x',
            status: TaskStatus.running,
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      // None of it is in the project's folder.
      expect(
        Directory(project.rootPath).listSync().map((e) => p.basename(e.path)),
        ['projectspec.json'],
      );
    },
  );

  test(
    'the key of a folder is the same every time and differs between folders',
    () {
      expect(ProjectAppFiles.keyOf('/a/b'), ProjectAppFiles.keyOf('/a/b/'));
      expect(
        ProjectAppFiles.keyOf('/a/b'),
        isNot(ProjectAppFiles.keyOf('/a/c')),
      );
      expect(ProjectAppFiles.keyOf('/a/b').length, 16);
    },
  );
}
