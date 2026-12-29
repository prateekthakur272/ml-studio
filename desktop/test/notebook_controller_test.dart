import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/project_env.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_controller.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'notebook_fakes.dart';

void main() {
  late Directory root;
  late Project project;
  late FakeNotebookBackend backend;
  late MemoryNotebookSettings store;
  late NotebooksController notebooks;
  late String python;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mls-nb');
    project = Project(
      id: 'p',
      name: 'P',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    python = p.join(root.path, 'python');
    File(python).writeAsStringSync('');
    backend = FakeNotebookBackend();
    store = MemoryNotebookSettings()..saved[root.path] = {'python': python};
    notebooks = NotebooksController(
      backend,
      LogStore(),
      store: store,
      autosaveDelay: const Duration(milliseconds: 30),
    );
  });
  tearDown(() {
    notebooks.dispose();
    root.deleteSync(recursive: true);
  });

  Future<NotebookController> opened(List<NbCell> cells) async {
    final path = p.join(root.path, 'work.ipynb');
    File(path).writeAsStringSync(NotebookFile(cells: cells).toJsonText());
    final controller = notebooks.open(project, path);
    await controller.load();
    return controller;
  }

  Future<void> trustIt(NotebookController c) async {
    await c.trust();
    expect(c.trusted, isTrue);
  }

  test(
    'a notebook is created, opened and saved as a Jupyter notebook',
    () async {
      final path = notebooks.create(project);
      expect(p.basename(path), 'Untitled.ipynb');
      expect(p.basename(notebooks.create(project)), 'Untitled-1.ipynb');
      final controller = notebooks.open(project, path);
      await controller.load();
      expect(controller.file!.cells, hasLength(1));
      controller.setSource(controller.file!.cells.first.id, 'x = 1');
      expect(controller.dirty, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 150)); // autosave
      expect(controller.dirty, isFalse);
      final saved = jsonDecode(File(path).readAsStringSync()) as Map;
      expect((saved['cells'] as List).first['source'], ['x = 1']);
    },
  );

  test('a file that is not a notebook is reported, not opened', () async {
    final path = p.join(root.path, 'bad.ipynb')
      ..let((f) => File(f).writeAsStringSync('{}'));
    final controller = notebooks.open(project, path);
    await controller.load();
    expect(controller.file, isNull);
    expect(controller.loadError, contains('not a Jupyter notebook'));
  });

  test('nothing runs until the notebook is trusted', () async {
    final c = await opened([NbCell(type: 'code', source: 'a')]);
    await c.runCell(c.file!.cells.first.id);
    expect(backend.ran, isEmpty);
    expect(c.notice, contains('not been trusted'));
    await trustIt(c);
    expect(store.saved[root.path]!['trusted'], ['work.ipynb']);
    await c.runCell(c.file!.cells.first.id);
    expect(backend.ran, ['a']);
  });

  test(
    'the kernel starts with the chosen Python, folder and variables',
    () async {
      final c = await opened([NbCell(type: 'code', source: 'a')]);
      await trustIt(c);
      await c.runAll();
      final (path, chosen, folder, env) = backend.started.single;
      expect(path, c.path);
      expect(chosen, python);
      expect(folder, root.path);
      expect(env['MLSTUDIO_PROJECT'], root.path);
      expect(env['MLSTUDIO_MODELS'], p.join(root.path, 'models'));
    },
  );

  test('without a Python the reason is shown and nothing starts', () async {
    store.saved[root.path] = {};
    final fresh = NotebooksController(backend, LogStore(), store: store);
    addTearDown(fresh.dispose);
    final path = p.join(root.path, 'w.ipynb');
    File(path).writeAsStringSync(NotebookFile.blank().toJsonText());
    final c = fresh.open(project, path);
    await c.load();
    await c.trust();
    await c.runAll();
    expect(c.notice, contains('Choose a Python'));
    expect(backend.started, isEmpty);
  });

  test('outputs are collected: prints join, values, images, errors', () async {
    backend.script['a'] = [
      {'type': 'stream', 'name': 'stdout', 'text': 'one\n'},
      {'type': 'stream', 'name': 'stdout', 'text': 'two\n'},
      {
        'type': 'result',
        'data': {'text/plain': '3'},
        'execution_count': 1,
      },
      {
        'type': 'display',
        'data': {'image/png': 'AAAA'},
        'display_id': 'd1',
      },
      {
        'type': 'display',
        'data': {'image/png': 'BBBB'},
        'display_id': 'd1',
        'update': true,
      },
    ];
    final c = await opened([
      NbCell(
        type: 'code',
        source: 'a',
        outputs: [
          {'output_type': 'stream', 'name': 'stdout', 'text': 'old'},
        ],
      ),
    ]);
    await trustIt(c);
    await c.runAll();
    final cell = c.file!.cells.first;
    expect(cell.executionCount, 1);
    expect(cell.outputs.map((o) => o['output_type']), [
      'stream',
      'execute_result',
      'display_data',
    ]);
    expect(cell.outputs[0]['text'], 'one\ntwo\n');
    expect((cell.outputs[2]['data'] as Map)['image/png'], 'BBBB');
    expect(c.dirty || File(c.path).readAsStringSync().contains('BBBB'), isTrue);
  });

  test('an error stops the cells after it', () async {
    backend.script['bad'] = [
      {
        'type': 'error',
        'ename': 'ValueError',
        'evalue': 'x',
        'traceback': ['tb'],
      },
    ];
    final c = await opened([
      NbCell(type: 'code', source: 'ok'),
      NbCell(type: 'code', source: 'bad'),
      NbCell(type: 'code', source: 'never'),
      NbCell(type: 'markdown', source: '# skipped'),
    ]);
    await trustIt(c);
    await c.runAll();
    expect(backend.ran, ['ok', 'bad']);
    expect(c.file!.cells[1].outputs.single['ename'], 'ValueError');
    expect(c.busy, isFalse);
  });

  test('run-from runs the rest, and markdown cells are never run', () async {
    final c = await opened([
      NbCell(type: 'code', source: 'one'),
      NbCell(type: 'markdown', source: 'text'),
      NbCell(type: 'code', source: 'two'),
      NbCell(type: 'code', source: 'three'),
    ]);
    await trustIt(c);
    await c.runFrom(c.file!.cells[2].id);
    expect(backend.ran, ['two', 'three']);
  });

  test('interrupting drops what was waiting', () async {
    backend.hold = Completer<void>();
    final c = await opened([
      NbCell(type: 'code', source: 'slow'),
      NbCell(type: 'code', source: 'after'),
    ]);
    await trustIt(c);
    final running = c.runAll();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.runningId, c.file!.cells.first.id);
    expect(c.queued, [c.file!.cells[1].id]);
    await c.interrupt();
    await running;
    expect(backend.interrupts, 1);
    expect(backend.ran, ['slow']);
    expect(c.busy, isFalse);
  });

  test('a dead kernel says so and the next run starts a new one', () async {
    backend.script['x'] = [];
    final c = await opened([NbCell(type: 'code', source: 'x')]);
    await trustIt(c);
    await c.runAll();
    backend.kernel = const KernelState(state: 'dead', problem: 'gone');
    await c.runAll();
    expect(backend.started, hasLength(2));
  });

  test('cells can be added, moved, retyped, cleared and deleted', () async {
    final c = await opened([
      NbCell(
        type: 'code',
        source: 'a',
        outputs: [
          {'output_type': 'stream', 'name': 'stdout', 'text': 'x'},
        ],
      ),
    ]);
    final first = c.file!.cells.first.id;
    c.select(first);
    final added = c.addCell(type: 'markdown', source: '# h');
    expect(c.file!.cells.map((x) => x.source), ['a', '# h']);
    expect(c.selectedId, added.id);
    c.moveCell(added.id, -1);
    expect(c.file!.cells.first.id, added.id);
    c.moveCell(added.id, -1); // at the top already
    expect(c.file!.cells.first.id, added.id);
    c.setType(first, 'markdown');
    expect(c.file!.cells.last.outputs, isEmpty);
    c.clearOutputs();
    c.deleteCell(first);
    c.deleteCell(added.id);
    expect(c.file!.cells, hasLength(1)); // never none
  });

  test('a change made elsewhere is not overwritten without asking', () async {
    final c = await opened([NbCell(type: 'code', source: 'a')]);
    c.setSource(c.file!.cells.first.id, 'mine');
    File(c.path).writeAsStringSync(
      NotebookFile(
        cells: [NbCell(type: 'code', source: 'theirs')],
      ).toJsonText(),
    );
    File(c.path)
        .setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    await c.save();
    expect(c.conflict, isTrue);
    expect(File(c.path).readAsStringSync(), contains('theirs'));
    await c.save(overwrite: true);
    expect(File(c.path).readAsStringSync(), contains('mine'));
    expect(c.conflict, isFalse);

    c.setSource(c.file!.cells.first.id, 'again');
    File(c.path)
        .setLastModifiedSync(DateTime.now().add(const Duration(seconds: 9)));
    await c.save();
    await c.reloadFromDisk();
    expect(c.file!.cells.first.source, 'mine');
  });

  test('closing a notebook keeps its edits', () async {
    final c = await opened([NbCell(type: 'code', source: 'a')]);
    c.setSource(c.file!.cells.first.id, 'kept');
    notebooks.close(c.path);
    expect(File(c.path).readAsStringSync(), contains('kept'));
  });

  group('which Python a project uses', () {
    test(
      'the one chosen for the project, else the project’s own, else none',
      () async {
        final own = ProjectEnv.pythonOf(root.path);
        File(own)
          ..createSync(recursive: true)
          ..writeAsStringSync('');
        // Chosen for this project (set up in setUp).
        expect(notebooks.pythonFor(project), python);

        notebooks.setPython(project, null);
        expect(notebooks.pythonFor(project), own);

        File(own).deleteSync();
        expect(notebooks.pythonFor(project), isNull);
      },
    );

    test('nothing app-wide is ever used instead', () async {
      // Another project's environment, and one in the app's folder, do not count.
      File(ProjectEnv.pythonOf('/elsewhere'));
      store.saved[root.path] = {};
      expect(notebooks.pythonFor(project), isNull);
    });

    test('a chosen Python that is gone is not used', () async {
      File(python).deleteSync();
      expect(notebooks.pythonFor(project), isNull);
    });

    test('stopping a project’s kernels leaves other projects’ alone', () async {
      final c = await opened([NbCell(type: 'code', source: 'x')]);
      await c.trust();
      await c.runAll();
      expect(backend.kernel.running, isTrue);
      final other = Project(
        id: 'other',
        name: 'O',
        rootPath: '/elsewhere',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      await notebooks.stopKernels(other);
      expect(backend.kernel.running, isTrue);
      await notebooks.stopKernels(project);
      expect(backend.kernel.running, isFalse);
    });
  });

  group('rename', () {
    test('moves the file, the trust and the open tab', () async {
      final c = await opened([NbCell(type: 'code', source: 'a')]);
      await c.trust();
      c.setSource(c.file!.cells.first.id, 'typed');
      final target = await notebooks.rename(project, c.path, 'Better name');
      expect(p.basename(target), 'Better name.ipynb');
      expect(File(p.join(root.path, 'work.ipynb')).existsSync(), isFalse);
      // What was typed is in the renamed file.
      expect(File(target).readAsStringSync(), contains('typed'));
      expect(notebooks.controller(p.join(root.path, 'work.ipynb')), isNull);
      expect(notebooks.isTrusted(project, target), isTrue);
      expect(
        notebooks.isTrusted(project, p.join(root.path, 'work.ipynb')),
        isFalse,
      );
      expect(store.saved[root.path]!['trusted'], ['Better name.ipynb']);
    });

    test('accepts the extension, and keeps the name when unchanged', () async {
      final c = await opened([NbCell(type: 'code')]);
      expect(
        p.basename(await notebooks.rename(project, c.path, 'x.IPYNB')),
        'x.ipynb',
      );
      final path = p.join(root.path, 'x.ipynb');
      expect(await notebooks.rename(project, path, 'x'), path);
    });

    test('refuses bad names, a name in use and a running notebook', () async {
      final c = await opened([NbCell(type: 'code', source: 'slow')]);
      File(p.join(root.path, 'taken.ipynb')).writeAsStringSync('{}');
      for (final (name, words) in [
        ('', 'Give the notebook a name'),
        ('   ', 'Give the notebook a name'),
        ('.ipynb', 'Give the notebook a name'),
        ('a/b', 'cannot contain'),
        ('a:b', 'cannot contain'),
        ('..', 'Choose another name'),
        ('taken', 'already exists'),
        ('Taken', 'already exists'),
      ]) {
        await expectLater(
          notebooks.rename(project, c.path, name),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(words),
            ),
          ),
          reason: name,
        );
      }
      expect(File(c.path).existsSync(), isTrue);

      backend.hold = Completer<void>();
      await c.trust();
      final running = c.runAll();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await expectLater(
        notebooks.rename(project, c.path, 'other'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'm',
            contains('Stop the running'),
          ),
        ),
      );
      await c.interrupt();
      await running;
    });

    test('stops the kernel, whose name is the old path', () async {
      final c = await opened([NbCell(type: 'code', source: 'x')]);
      await c.trust();
      await c.runAll();
      expect(backend.kernel.running, isTrue);
      await notebooks.rename(project, c.path, 'moved');
      expect(backend.kernel.state, 'none');
    });
  });
}

extension on String {
  void let(void Function(String) use) => use(this);
}
