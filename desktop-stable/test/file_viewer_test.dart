import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/files/file_content.dart';
import 'package:ml_studio_desktop/features/files/file_view.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'support.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('mls-files'));
  tearDown(() => root.deleteSync(recursive: true));

  File write(String name, Object content) {
    final file = File(p.join(root.path, name))..createSync(recursive: true);
    if (content is String) {
      file.writeAsStringSync(content);
    } else {
      file.writeAsBytesSync(content as List<int>);
    }
    return file;
  }

  FileContent read(File file) =>
      readFileForViewing(FileViewRequest(path: file.path, rootPath: root.path));

  group('reading', () {
    test('shows text as lines, handling all line endings', () {
      final content =
          read(write('a.txt', 'one\ntwo\r\nthree\rfour')) as TextFileContent;
      expect(content.lines, ['one', 'two', 'three', 'four']);
      expect(content.truncated, isFalse);
    });

    test('a trailing newline does not add an empty line', () {
      expect((read(write('a.txt', 'x\ny\n')) as TextFileContent).lines, [
        'x',
        'y',
      ]);
      expect((read(write('b.txt', 'only\n')) as TextFileContent).lines, [
        'only',
      ]);
    });

    test('keeps blank lines and unicode, and drops a byte-order mark', () {
      final bytes = [0xEF, 0xBB, 0xBF, ...utf8.encode('héllo\n\nwörld ✓')];
      final content = read(write('u.txt', bytes)) as TextFileContent;
      expect(content.lines, ['héllo', '', 'wörld ✓']);
    });

    test('an empty file is empty text, not an error', () {
      final content = read(write('empty.txt', '')) as TextFileContent;
      expect(content.lines, isEmpty);
      expect(content.sizeBytes, 0);
    });

    test('binary data is detected and not decoded', () {
      final content = read(write('m.bin', [0x50, 0x4B, 0x00, 0x04, 0x01]));
      expect(content, isA<BinaryFileContent>());
      expect((content as BinaryFileContent).reason, contains('binary'));
    });

    test('invalid UTF-8 is reported instead of shown garbled', () {
      final content = read(write('latin.txt', [0x63, 0x61, 0x66, 0xE9, 0x0A]));
      expect(content, isA<BinaryFileContent>());
      expect((content as BinaryFileContent).reason, contains('UTF-8'));
    });

    test('a large file is cut at the limit, on a character boundary', () {
      // "é" is two bytes, so the cut can land in the middle of one.
      final text = 'é' * (ViewLimits.maxTextBytes ~/ 2 + 10);
      final content = read(write('big.txt', text)) as TextFileContent;
      expect(content.truncated, isTrue);
      expect(content.sizeBytes, text.length * 2);
      expect(
        content.lines.single.length,
        lessThanOrEqualTo(ViewLimits.maxLineChars + 1),
      );
    });

    test('very long lines are cut for display and flagged', () {
      final content = read(write('min.json', 'x' * 50000)) as TextFileContent;
      expect(content.longLinesCut, isTrue);
      expect(content.lines.single.length, ViewLimits.maxLineChars + 1);
    });

    test('the line count is bounded', () {
      final content = read(write('many.txt', '\n' * 300000)) as TextFileContent;
      expect(content.lines.length, ViewLimits.maxLines);
      expect(content.truncated, isTrue);
    });

    test('images are recognised by extension', () {
      expect(read(write('a.PNG', [1, 2, 3])), isA<ImageFileContent>());
    });

    test('never changes the file', () {
      final file = write('keep.txt', 'original');
      final before = file.statSync().modified;
      read(file);
      expect(file.readAsStringSync(), 'original');
      expect(file.statSync().modified, before);
    });
  });

  group('safety', () {
    test('a missing file is reported, not thrown', () {
      final content = read(File(p.join(root.path, 'gone.txt')));
      expect(content, isA<FileReadFailure>());
      expect((content as FileReadFailure).missing, isTrue);
    });

    test('a folder is not a file', () {
      Directory(p.join(root.path, 'sub')).createSync();
      final content = readFileForViewing(
        FileViewRequest(path: p.join(root.path, 'sub'), rootPath: root.path),
      );
      expect(
        (content as FileReadFailure).message,
        contains('not a regular file'),
      );
    });

    test('files outside the project are refused, including by ../', () {
      final outside = File(
        p.join(root.parent.path, 'mls-outside-${root.hashCode}.txt'),
      )..writeAsStringSync('secret');
      addTearDown(outside.deleteSync);
      for (final path in [
        outside.path,
        p.join(root.path, '..', p.basename(outside.path)),
      ]) {
        final content = readFileForViewing(
          FileViewRequest(path: path, rootPath: root.path),
        );
        expect(content, isA<FileReadFailure>(), reason: path);
        expect(
          (content as FileReadFailure).message,
          contains('inside the project'),
        );
      }
    });

    test('a symbolic link cannot lead out of the project', () {
      final outside = File(
        p.join(root.parent.path, 'mls-target-${root.hashCode}.txt'),
      )..writeAsStringSync('secret');
      addTearDown(outside.deleteSync);
      final link = Link(p.join(root.path, 'link.txt'))
        ..createSync(outside.path);
      final content = readFileForViewing(
        FileViewRequest(path: link.path, rootPath: root.path),
      );
      expect(content, isA<FileReadFailure>());
    });

    test('a link to a file inside the project is fine', () {
      final target = write('real.txt', 'hi');
      final link = Link(p.join(root.path, 'alias.txt'))
        ..createSync(target.path);
      final content = readFileForViewing(
        FileViewRequest(path: link.path, rootPath: root.path),
      );
      expect((content as TextFileContent).lines, ['hi']);
    });

    test('a sibling folder with the same prefix is not "inside"', () {
      final sibling = Directory('${root.path}-extra')..createSync();
      addTearDown(() => sibling.deleteSync(recursive: true));
      final file = File(p.join(sibling.path, 'x.txt'))..writeAsStringSync('x');
      final content = readFileForViewing(
        FileViewRequest(path: file.path, rootPath: root.path),
      );
      expect(content, isA<FileReadFailure>());
    });

    test('an unreadable file gives a permission message', () {
      final file = write('locked.txt', 'x');
      Process.runSync('chmod', ['000', file.path]);
      addTearDown(() => Process.runSync('chmod', ['644', file.path]));
      final content = read(file);
      expect(content, isA<FileReadFailure>());
      expect(
        (content as FileReadFailure).message,
        contains('permission denied'),
      );
    }, skip: Platform.isWindows ? 'chmod is not available' : false);
  });

  group('viewer', () {
    Future<void> pumpView(
      WidgetTester tester,
      FakeServices fake,
      FileContent content, {
      FileLoader? loader,
      String path = '/p/src/main.py',
    }) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        withServices(
          fake,
          FileView(
            path: path,
            rootPath: '/p',
            loader: loader ?? (_) async => content,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows numbered lines, is read-only, and has no editor', (
      tester,
    ) async {
      final fake = FakeServices();
      await pumpView(
        tester,
        fake,
        const TextFileContent(
          '/p/src/main.py',
          42,
          lines: ['import os', '', 'print(1)'],
        ),
      );
      expect(find.text('src/main.py'), findsOneWidget);
      expect(find.text('Read-only'), findsOneWidget);
      expect(find.text('3 lines · 42 B · UTF-8'), findsOneWidget);
      expect(find.text('import os'), findsOneWidget);
      expect(find.text('print(1)'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // the last line number
      // Nothing here accepts typing.
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('warns when only part of the file is shown', (tester) async {
      await pumpView(
        tester,
        FakeServices(),
        const TextFileContent(
          '/p/big.log',
          5 * 1024 * 1024,
          lines: ['x'],
          truncated: true,
          longLinesCut: true,
        ),
        path: '/p/big.log',
      );
      expect(
        find.textContaining('Showing only the start of this file'),
        findsOneWidget,
      );
      expect(find.textContaining('Lines longer than'), findsOneWidget);
    });

    testWidgets('says which limit applied when a file is cut', (tester) async {
      // Few bytes but too many lines: the byte figure would make no sense.
      await pumpView(
        tester,
        FakeServices(),
        const TextFileContent(
          '/p/many.txt',
          600000,
          lines: ['x'],
          truncated: true,
        ),
        path: '/p/many.txt',
      );
      expect(find.textContaining('first 100000 lines'), findsOneWidget);
      expect(find.textContaining('MiB of'), findsNothing);
    });

    testWidgets('explains binary, empty and unreadable files', (tester) async {
      await pumpView(
        tester,
        FakeServices(),
        const BinaryFileContent(
          '/p/m.bin',
          2048,
          'This file contains binary data, not text.',
        ),
      );
      expect(find.text('Not shown'), findsOneWidget);
      expect(find.textContaining('Only text and images'), findsOneWidget);

      await pumpView(
        tester,
        FakeServices(),
        const TextFileContent('/p/e.txt', 0, lines: []),
      );
      expect(find.text('This file is empty'), findsOneWidget);

      await pumpView(
        tester,
        FakeServices(),
        const FileReadFailure(
          '/p/x',
          'This file no longer exists.',
          missing: true,
        ),
      );
      expect(find.text('File not found'), findsOneWidget);
    });

    testWidgets('Reload reads the file again', (tester) async {
      var reads = 0;
      await pumpView(
        tester,
        FakeServices(),
        const FileReadFailure('/p/x', 'gone', missing: true),
        loader: (_) async {
          reads++;
          return TextFileContent('/p/src/main.py', 1, lines: ['v$reads']);
        },
      );
      expect(find.text('v1'), findsOneWidget);
      await tester.tap(find.byTooltip('Reload from disk'));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('v2'), findsOneWidget);
    });

    testWidgets('copies the path and reveals the file', (tester) async {
      final fake = FakeServices();
      await pumpView(
        tester,
        fake,
        const TextFileContent('/p/src/main.py', 1, lines: ['x']),
      );
      await tester.tap(find.byTooltip('Copy path'));
      expect(fake.copied.single, '/p/src/main.py');
    });

    testWidgets('a large file stays fast: only visible lines are built', (
      tester,
    ) async {
      final lines = [for (var i = 0; i < 100000; i++) 'line $i'];
      await pumpView(
        tester,
        FakeServices(),
        TextFileContent('/p/src/main.py', 900000, lines: lines),
      );
      expect(
        tester.widgetList(find.textContaining('line ')).length,
        lessThan(80),
      );
      expect(find.text('100000 lines · 878.9 KiB · UTF-8'), findsOneWidget);
    });
  });

  group('in the explorer', () {
    testWidgets('clicking a file in Files view opens it read-only in a tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = quietLog();
      final worker = WorkerManager(null);
      final repository = MemoryProjects();
      final projects = ProjectsController(repository, log);
      await projects.load();
      // Creating a project makes its own folder under the chosen one.
      await projects.create('Demo', root.path);
      final projectRoot = projects.projects.single.rootPath;
      Directory(p.join(projectRoot, 'src')).createSync(recursive: true);
      File(p.join(projectRoot, 'README.md'))
          .writeAsStringSync('# Demo\nhello world');
      File(p.join(projectRoot, 'src', 'train.py'))
          .writeAsStringSync('print("hi")\n');
      File(p.join(projectRoot, 'weights.bin')).writeAsBytesSync([0, 1, 2, 3]);
      final fake = FakeServices();
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => root.path,
          models: ModelsController(MemoryArtifacts(), worker, log),
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
          services: fake.services,
        ),
      );
      await tester.pumpAndSettle();

      // Switch the explorer to the Files view.
      await tester.tap(find.byTooltip('Switch explorer view'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();

      // Files are read in a background isolate, which needs real time: wait
      // until the loading spinner is gone.
      Future<void> settle() async {
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 16));
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('README.md'));
      await settle();
      expect(find.text('hello world'), findsOneWidget);
      expect(find.text('Read-only'), findsOneWidget);
      expect(
        find.byKey(
          ValueKey('tab-$fileTabPrefix${p.join(projectRoot, 'README.md')}'),
        ),
        findsOneWidget,
      );

      // Another file opens in its own tab; the first stays open.
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('train.py'));
      await settle();
      expect(find.text('print("hi")'), findsOneWidget);
      expect(find.text('README.md'), findsWidgets);

      await tester.tap(find.text('weights.bin'));
      await settle();
      expect(find.text('Not shown'), findsOneWidget);

      // The files on disk are untouched.
      expect(
        File(p.join(projectRoot, 'README.md')).readAsStringSync(),
        '# Demo\nhello world',
      );
    });
  });
}
