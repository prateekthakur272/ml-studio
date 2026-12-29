import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/notebooks/ansi_text.dart';
import 'package:ml_studio_desktop/features/notebooks/markdown_view.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_controller.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_view.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_desktop/features/notebooks/python_highlight.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import 'notebook_fakes.dart';
import 'support.dart';

/// A 1x1 PNG, as base64.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

void main() {
  late Directory root;
  late Project project;
  late FakeNotebookBackend backend;
  late MemoryNotebookSettings store;
  late NotebooksController notebooks;
  var openedPackages = 0;

  setUp(() {
    openedPackages = 0;
    root = Directory.systemTemp.createTempSync('mls-nbv');
    project = Project(
      id: 'p',
      name: 'P',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    final python = p.join(root.path, 'python')
      ..let((f) => File(f).writeAsStringSync(''));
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

  Future<NotebookController> pump(
    WidgetTester tester,
    List<NbCell> cells,
  ) async {
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final path = p.join(root.path, 'work.ipynb');
    File(path).writeAsStringSync(NotebookFile(cells: cells).toJsonText());
    final controller = notebooks.open(project, path);
    await tester.runAsync(controller.load);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        NotebookView(
          controller: controller,
          onManagePackages: () => openedPackages++,
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('cells, markdown and every kind of output are shown', (
    tester,
  ) async {
    await pump(tester, [
      NbCell(
        type: 'markdown',
        source: '# Heading\n\nSome **bold** text\n\n- one\n- two',
      ),
      NbCell(
        type: 'code',
        source: 'print(1)',
        executionCount: 4,
        outputs: [
          {'output_type': 'stream', 'name': 'stdout', 'text': 'hello\n'},
          {
            'output_type': 'execute_result',
            'execution_count': 4,
            'metadata': <String, Object?>{},
            'data': {'text/plain': '42'},
          },
          {
            'output_type': 'display_data',
            'metadata': <String, Object?>{},
            'data': {'image/png': _png, 'text/plain': '<Figure>'},
          },
          {
            'output_type': 'error',
            'ename': 'ValueError',
            'evalue': 'bad',
            'traceback': ['\u001b[31mValueError\u001b[0m: bad'],
          },
        ],
      ),
    ]);
    expect(find.text('Heading'), findsOneWidget);
    expect(find.textContaining('Some '), findsWidgets);
    expect(find.text('two'), findsOneWidget);
    expect(find.text('[4]:'), findsOneWidget);
    expect(find.text('hello\n', findRichText: true), findsOneWidget);
    expect(find.textContaining('42', findRichText: true), findsWidgets);
    expect(find.byType(Image), findsOneWidget);
    // Colour codes are not shown as characters.
    expect(find.textContaining('[31m', findRichText: true), findsNothing);
    expect(
      find.textContaining('ValueError: bad', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('a file that is not a notebook says so', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final path = p.join(root.path, 'bad.ipynb')
      ..let((f) => File(f).writeAsStringSync('[1]'));
    final controller = notebooks.open(project, path);
    await tester.runAsync(controller.load);
    await tester.pumpWidget(
      withServices(FakeServices(), NotebookView(controller: controller)),
    );
    expect(find.textContaining('not a Jupyter notebook'), findsOneWidget);
  });

  testWidgets('running asks for trust once, then runs and shows the output', (
    tester,
  ) async {
    backend.script['print(1)'] = [
      {'type': 'stream', 'name': 'stdout', 'text': 'one\n'},
    ];
    final c = await pump(tester, [NbCell(type: 'code', source: 'print(1)')]);
    expect(find.byKey(const ValueKey('trust-banner')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nb-run')));
    await tester.pumpAndSettle();
    expect(find.text('Run this notebook?'), findsOneWidget);
    expect(backend.ran, isEmpty);
    await tester.tap(find.byKey(const ValueKey('trust-yes')));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(backend.ran, ['print(1)']);
    expect(c.trusted, isTrue);
    expect(find.byKey(const ValueKey('trust-banner')), findsNothing);
    expect(find.text('one\n', findRichText: true), findsOneWidget);
    expect(find.text('[1]:'), findsOneWidget);
  });

  testWidgets('Shift+Enter runs the cell and moves on, adding one at the end', (
    tester,
  ) async {
    final c = await pump(tester, [NbCell(type: 'code', source: 'x = 1')]);
    await c.trust();
    await tester.tap(find.byKey(ValueKey('editor-${c.file!.cells.first.id}')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(backend.ran, ['x = 1']);
    expect(c.file!.cells, hasLength(2));
    expect(c.selectedId, c.file!.cells.last.id);
  });

  testWidgets('typing is kept, and the cell bar edits the structure', (
    tester,
  ) async {
    final c = await pump(tester, [NbCell(type: 'code', source: '')]);
    final id = c.file!.cells.first.id;
    await tester.enterText(find.byKey(ValueKey('editor-$id')), 'a = 1');
    expect(c.file!.cells.first.source, 'a = 1');
    await tester.pump();
    expect(find.text('Saving…'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nb-add-markdown')));
    await tester.pump();
    expect(c.file!.cells, hasLength(2));
    expect(c.file!.cells.last.type, 'markdown');
    // The new cell is selected: its bar can move and delete it.
    await tester.tap(find.byKey(const ValueKey('cell-up')));
    await tester.pump();
    expect(c.file!.cells.first.type, 'markdown');
    await tester.tap(find.byKey(const ValueKey('cell-delete')));
    await tester.pump();
    expect(c.file!.cells, hasLength(1));
    await tester.pump(const Duration(seconds: 4)); // autosave, tooltips
    await tester.pumpWidget(const SizedBox());
    notebooks.close(c.path);
  });

  testWidgets('a change made elsewhere asks what to keep', (tester) async {
    final c = await pump(tester, [NbCell(type: 'code', source: 'mine')]);
    c.setSource(c.file!.cells.first.id, 'changed');
    File(c.path).writeAsStringSync(
      NotebookFile(
        cells: [NbCell(type: 'code', source: 'theirs')],
      ).toJsonText(),
    );
    File(c.path)
        .setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    await c.save();
    await tester.pump();
    expect(find.textContaining('changed outside ML Studio'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('conflict-reload')));
    // Reading a file is several steps of real I/O; each waits for the next frame.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    expect(find.textContaining('changed outside'), findsNothing);
    expect(c.file!.cells.first.source, 'theirs');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox());
    notebooks.close(c.path);
  });

  testWidgets(
    'without a Python the kernel dialog explains and offers to make one',
    (tester) async {
      store.saved[root.path] = {};
      final c = await pump(tester, [NbCell(type: 'code', source: 'x')]);
      await c.trust();
      await tester.tap(find.byKey(const ValueKey('nb-run-all')));
      await tester.pump();
      expect(find.textContaining('Choose a Python'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nb-kernel')));
      await tester.pumpAndSettle();
      expect(find.text('Python for notebooks'), findsOneWidget);
      expect(find.textContaining('No Python is set up'), findsOneWidget);
      expect(find.textContaining('no Python environment yet'), findsOneWidget);
      // The way forward is the package manager, which opens from here.
      await tester.tap(find.byKey(const ValueKey('kernel-packages')));
      await tester.pumpAndSettle();
      expect(openedPackages, 1);
      expect(find.text('Python for notebooks'), findsNothing);
    },
  );

  test('terminal colours become styled text, other codes vanish', () {
    final spans = ansiSpans(
      'a\u001b[1;31mred\u001b[0m b\u001b[2K\u001b[38;5;200mx',
      const TextStyle(),
      lightPalForTest,
    );
    expect(spans.map((s) => s.text).join(), 'ared bx');
    expect(spans[1].style!.color, lightPalForTest.err);
    expect(stripAnsi('\u001b[31mhi\u001b[0m'), 'hi');
  });

  testWidgets('Python is coloured as it is typed', (tester) async {
    final controller = PythonController(
      text: 'def f(x):  # note\n    return "s" + str(3)',
    );
    late TextSpan span;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          span = controller.buildTextSpan(
            context: context,
            style: const TextStyle(),
            withComposing: false,
          );
          return const SizedBox();
        },
      ),
    );
    final text = span.children!.cast<TextSpan>();
    expect(text.map((s) => s.text).join(), controller.text);
    Color? colourOf(String word) =>
        text.firstWhere((s) => s.text == word).style?.color;
    expect(colourOf('def'), isNotNull);
    expect(colourOf('"s"'), isNotNull);
    expect(colourOf('# note'), isNotNull);
    expect(colourOf('3'), isNotNull);
  });

  testWidgets('markdown shows headings, lists, code and emphasis', (
    tester,
  ) async {
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        const SingleChildScrollView(
          child: MarkdownView(
            '## Title\n\n1. first\n2. second\n\n```\ncode here\n```\n\n> quoted\n\n`inline` and *it*',
          ),
        ),
      ),
    );
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('code here'), findsOneWidget);
    expect(find.textContaining('quoted', findRichText: true), findsOneWidget);
  });
}

extension on String {
  void let(void Function(String) use) => use(this);
}

Pal get lightPalForTest => lightPal;
