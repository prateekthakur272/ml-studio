import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/core/persistence/project_app_files.dart';
import 'package:ml_studio_desktop/core/persistence/workspace_state.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart'
    show fileSignature;

void main() {
  fileSignatureTests();
  late Directory app;
  late Directory project;

  setUp(() {
    app = Directory.systemTemp.createTempSync('mlsapp');
    project = Directory.systemTemp.createTempSync('mlsproj');
    ProjectAppFiles.configure(app);
  });

  tearDown(() {
    app.deleteSync(recursive: true);
    project.deleteSync(recursive: true);
  });

  WorkspaceState sample() => const WorkspaceState(
    openTabs: ['overview', 'model:m1', 'play:m1', 'workflow:nightly'],
    activeTab: 'model:m1',
    navigator: 'runs',
    inspector: 'help',
    section: 'python',
    collapsed: ['experiments', 'data'],
    models: {
      'm1': ModelViewSaved(
        scale: 0.42,
        dx: -120.5,
        dy: 33,
        horizontal: true,
        selected: 'node7',
        signature: '1024:1700000000000',
      ),
    },
    playgrounds: {
      'm1': PlaygroundSaved(mode: 'image', provider: 'CoreMLExecutionProvider'),
    },
    datasets: {
      'd1': DatasetSaved(
        section: 'statistics',
        split: 'train',
        classIndex: 2,
        problemsOnly: true,
        annotated: true,
        thumb: 'large',
      ),
    },
  );

  test(
    'a dataset view with nothing odd in it is read back, and junk is not',
    () {
      expect(DatasetSaved.fromJson('x'), isNull);
      final read = DatasetSaved.fromJson({
        'section': 'problems',
        'classIndex': -4,
        'annotated': 'yes',
      })!;
      expect(read.section, 'problems');
      expect(read.classIndex, isNull, reason: 'no such class');
      expect(read.annotated, isFalse, reason: 'only a real true counts');
      expect(read.thumb, 'medium');
    },
  );

  test('what is saved comes back exactly', () {
    final store = WorkspaceStore(project.path);
    store.save(sample());
    store.flush();
    expect(WorkspaceStore(project.path).load(), sample());
  });

  test('it is saved in the app folder, never in the project', () {
    final store = WorkspaceStore(project.path);
    store.save(sample());
    store.flush();
    expect(store.file.path, startsWith(app.path));
    expect(project.listSync(), isEmpty);
  });

  test('nothing saved means nothing to restore', () {
    expect(WorkspaceStore(project.path).load(), isNull);
  });

  test('writes are put off and merged, and a flush writes at once', () async {
    final store = WorkspaceStore(
      project.path,
      delay: const Duration(milliseconds: 60),
    );
    store.save(sample());
    store.save(sample().copyWith(navigator: 'find'));
    expect(store.file.existsSync(), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(store.file.existsSync(), isTrue);
    expect(WorkspaceStore(project.path).load()!.navigator, 'find');
    store.save(sample().copyWith(navigator: 'issues'));
    store.flush();
    expect(WorkspaceStore(project.path).load()!.navigator, 'issues');
  });

  test('an unchanged state is not written again', () {
    final store = WorkspaceStore(project.path);
    store.save(sample());
    store.flush();
    final stamp = store.file.lastModifiedSync();
    store.file.setLastModifiedSync(stamp.subtract(const Duration(hours: 1)));
    final before = store.file.lastModifiedSync();
    store.save(sample());
    store.flush();
    expect(store.file.lastModifiedSync(), before);
  });

  test('a damaged file is set aside and defaults are used', () {
    final store = WorkspaceStore(project.path);
    store.file.parent.createSync(recursive: true);
    store.file.writeAsStringSync('{ not json');
    expect(store.load(), isNull);
    expect(File('${store.file.path}.corrupt').existsSync(), isTrue);
    expect(store.file.existsSync(), isFalse);
    // And the next save starts clean.
    store.save(sample());
    store.flush();
    expect(WorkspaceStore(project.path).load(), sample());
  });

  test('a file of the wrong shape is set aside too', () {
    final store = WorkspaceStore(project.path);
    store.file.parent.createSync(recursive: true);
    store.file.writeAsStringSync('[1, 2]');
    expect(store.load(), isNull);
  });

  test('values are checked: bad ones are dropped, odd ones clamped', () {
    final state = WorkspaceState.fromJson({
      'openTabs': ['overview', 7, '', 'x' * 400, 'model:a'],
      'activeTab': 'not-open',
      'navigator': 5,
      'models': {
        'ok': {'scale': 99, 'dx': 1e12, 'dy': -3},
        'bad': {'scale': 'big', 'dx': 0, 'dy': 0},
        'nan': {'scale': double.nan, 'dx': 0, 'dy': 0},
      },
      'playgrounds': {
        'm': {'mode': 'text'},
      },
    });
    expect(state.openTabs, ['overview', 'model:a']);
    expect(state.activeTab, isNull, reason: 'it must be one of the open tabs');
    expect(state.navigator, 'project');
    expect(state.models.keys, ['ok']);
    expect(state.models['ok']!.scale, ModelViewSaved.maxScale);
    expect(state.models['ok']!.dx, 1e6);
    expect(state.playgrounds['m']!.mode, 'text');
  });

  test('the number of tabs and entries is bounded', () {
    final state = WorkspaceState.fromJson({
      'openTabs': [for (var i = 0; i < 200; i++) 't$i'],
      'models': {
        for (var i = 0; i < 500; i++) 'm$i': {'scale': 1, 'dx': 0, 'dy': 0},
      },
    });
    expect(state.openTabs, hasLength(WorkspaceState.maxTabs));
    expect(state.models, hasLength(WorkspaceState.maxEntries));
  });

  test('the file holds no picture, text or path of a file, only names', () {
    final text = jsonEncode(sample().toJson());
    expect(text, isNot(contains('base64')));
    expect(sample().playgrounds['m1']!.toJson().keys, ['mode', 'provider']);
  });
}

void fileSignatureTests() {
  test('a model file has a signature that changes when the file does', () {
    final dir = Directory.systemTemp.createTempSync('mlssig');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/m.onnx')..writeAsStringSync('one');
    final before = fileSignature(file.path);
    expect(before, isNotNull);
    expect(fileSignature(file.path), before);
    file.writeAsStringSync('one and more');
    expect(fileSignature(file.path), isNot(before));
    expect(fileSignature('${dir.path}/nothing.onnx'), isNull);
    expect(fileSignature(dir.path), isNull, reason: 'a folder is not a model');
  });
}
