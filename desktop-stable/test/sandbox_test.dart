import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/project_app_files.dart';
import 'package:ml_studio_desktop/core/persistence/project_sandbox.dart';
import 'package:ml_studio_desktop/features/notebooks/kernel_dialog.dart';
import 'package:ml_studio_desktop/features/notebooks/notebook_file.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_desktop/features/projects/sandbox_settings.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import 'notebook_fakes.dart';
import 'support.dart';

void main() {
  late Directory root;
  late Project project;
  late FakeNotebookBackend backend;
  late NotebooksController notebooks;
  late String python;

  late Directory app;

  setUp(() {
    app = Directory.systemTemp.createTempSync('mls-sbx-app');
    ProjectAppFiles.configure(app);
    root = Directory.systemTemp.createTempSync('mls-sbx');
    project = Project(
      id: 'p',
      name: 'P',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    python = p.join(root.path, 'python')
      ..let((f) => File(f).writeAsStringSync(''));
    backend = FakeNotebookBackend();
    notebooks = NotebooksController(
      backend,
      LogStore(),
      store: MemoryNotebookSettings()..saved[root.path] = {'python': python},
      extraReadable: (_) => ['/data/pets', '/models/net.onnx'],
    );
  });
  tearDown(() {
    notebooks.dispose();
    root.deleteSync(recursive: true);
    app.deleteSync(recursive: true);
  });

  group('the policy is the project’s, kept by the app', () {
    test('is closed when there is none, or it is broken', () {
      expect(ProjectSandbox.read(root.path).network, isFalse);
      expect(ProjectSandbox.read(root.path).readable, isEmpty);
      File(ProjectSandbox.fileOf(root.path))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{"network": ');
      expect(ProjectSandbox.read(root.path), same(ProjectSandbox.closed));
    });

    test('is kept in the app\'s folder, not in the project, and read back', () {
      const policy = ProjectSandbox(network: true, readable: ['/data/shared']);
      policy.write(root.path);
      expect(File(ProjectSandbox.fileOf(root.path)).existsSync(), isTrue);
      final back = ProjectSandbox.read(root.path);
      expect(back.network, isTrue);
      expect(back.readable, ['/data/shared']);
      expect(p.isWithin(root.path, ProjectSandbox.fileOf(root.path)), isFalse);
    });

    test(
      'only a plain true opens the network, and folders must be absolute',
      () {
        for (final value in ['yes', 1, 'true', null, []]) {
          expect(ProjectSandbox.fromJson({'network': value}).network, isFalse);
        }
        final policy = ProjectSandbox.fromJson({
          'readable': ['/ok', 'relative', 3, '../up'],
        });
        expect(policy.readable, ['/ok']);
      },
    );
  });

  group('what a kernel is told', () {
    test('the project’s folder is the one place it may change', () {
      final request = notebooks.sandboxRequest(project);
      expect(request['writable'], [root.path]);
      expect(request['network'], false);
      // The project's datasets and models are readable without being asked.
      expect(request['readable'], ['/data/pets', '/models/net.onnx']);
    });

    test('the project’s choices are added, without repeats', () async {
      await notebooks.setSandbox(
        project,
        const ProjectSandbox(network: true, readable: ['/data/pets', '/more']),
      );
      final request = notebooks.sandboxRequest(project);
      expect(request['network'], true);
      expect(request['readable'], ['/data/pets', '/models/net.onnx', '/more']);
    });

    test('two projects do not share a policy', () async {
      final other = Directory.systemTemp.createTempSync('mls-sbx2');
      addTearDown(() => other.deleteSync(recursive: true));
      final second = Project(
        id: 'q',
        name: 'Q',
        rootPath: other.path,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      await notebooks.setSandbox(project, const ProjectSandbox(network: true));
      expect(notebooks.sandboxOf(project).network, isTrue);
      expect(notebooks.sandboxOf(second).network, isFalse);
      expect(notebooks.sandboxRequest(second)['writable'], [other.path]);
    });

    test(
      'a kernel starts with the policy, and a change stops running ones',
      () async {
        final path = p.join(root.path, 'work.ipynb');
        File(path).writeAsStringSync(
          NotebookFile(
            cells: [NbCell(type: 'code', source: 'x')],
          ).toJsonText(),
        );
        final c = notebooks.open(project, path);
        await c.load();
        await c.trust();
        await c.runAll();
        expect(backend.sandboxes.single['network'], false);
        expect(backend.kernel.running, isTrue);

        await notebooks.setSandbox(
          project,
          const ProjectSandbox(network: true),
        );
        expect(backend.kernel.running, isFalse); // stopped: the old policy

        await c.runAll();
        expect(backend.sandboxes.last['network'], true);
        expect(jsonEncode(backend.sandboxes.last), contains(root.path));
      },
    );
  });

  group('the screens', () {
    testWidgets('project settings change the policy', (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var picked = '/data/extra';
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          SingleChildScrollView(
            child: SandboxSettings(
              project: project,
              notebooks: notebooks,
              pickFolder: () async => picked,
            ),
          ),
        ),
      );
      expect(
        find.textContaining('rest of your home folder is closed'),
        findsOneWidget,
      );
      expect(find.text('None.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sandbox-network')));
      await tester.pumpAndSettle();
      expect(notebooks.sandboxOf(project).network, isTrue);
      expect(find.textContaining('send anything it can read'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sandbox-add')));
      await tester.pumpAndSettle();
      expect(find.text('/data/extra'), findsOneWidget);
      expect(notebooks.sandboxOf(project).readable, ['/data/extra']);
      // The same folder twice is one.
      await tester.tap(find.byKey(const ValueKey('sandbox-add')));
      await tester.pumpAndSettle();
      expect(notebooks.sandboxOf(project).readable, hasLength(1));
      picked = '/data/second';
      await tester.tap(find.byKey(const ValueKey('sandbox-add')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('sandbox-remove-/data/extra')),
      );
      await tester.pumpAndSettle();
      expect(notebooks.sandboxOf(project).readable, ['/data/second']);

      // It is in the project's own file, with the network choice kept.
      final saved = ProjectSandbox.read(root.path);
      expect(saved.network, isTrue);
      expect(saved.readable, ['/data/second']);
    });

    testWidgets(
      'the kernel dialog states the confinement and has the network switch',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          withServices(
            FakeServices(),
            KernelDialog(notebooks: notebooks, project: project),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Sandboxed by this project'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('kernel-network')));
        await tester.pumpAndSettle();
        expect(notebooks.sandboxOf(project).network, isTrue);
      },
    );
  });
}

extension on String {
  void let(void Function(String) use) => use(this);
}
