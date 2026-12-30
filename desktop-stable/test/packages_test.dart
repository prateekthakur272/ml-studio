import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/project_env.dart';
import 'package:ml_studio_desktop/features/packages/package_models.dart';
import 'package:ml_studio_desktop/features/packages/packages_backend.dart';
import 'package:ml_studio_desktop/features/packages/packages_controller.dart';
import 'package:ml_studio_desktop/features/packages/packages_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import 'support.dart';

class _Backend implements PackagesBackend {
  @override
  bool ready = true;
  final calls = <(String, Map<String, Object?>)>[];
  final cancelled = <String>[];

  /// What each kind of task does; a plain completion by default.
  final scripts = <String, Stream<TaskUpdate> Function(Map<String, Object?>)>{};

  @override
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  ) {
    calls.add((type, configuration));
    return scripts[type]?.call(configuration) ??
        Stream.fromIterable(const [TaskUpdate(status: TaskStatus.completed)]);
  }

  @override
  Future<void> cancel(String taskId) async => cancelled.add(taskId);

  Iterable<Map<String, Object?>> of(String type) =>
      calls.where((c) => c.$1 == type).map((c) => c.$2);
}

Map<String, Object?> package(
  String name,
  String version, {
  bool direct = false,
}) => {'name': name, 'version': version, 'direct': direct};

TaskUpdate done(Map<String, Object?> details) =>
    TaskUpdate(status: TaskStatus.completed, details: details);

void main() {
  late Directory root;
  late Project project;
  late _Backend backend;
  late PackagesController packages;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mls-pkg');
    project = Project(
      id: 'p',
      name: 'Pets',
      rootPath: root.path,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    backend = _Backend();
    packages = PackagesController(
      backend,
      LogStore(),
      pythonFolder: p.join(root.path, 'pythons'),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  group('the project’s environment and settings', () {
    test('lives in the project, and only there', () {
      expect(ProjectEnv.folderOf('/work/pets'), '/work/pets');
      expect(
        ProjectEnv.pythonOf('/work/pets'),
        startsWith(p.join('/work/pets', '.venv')),
      );
      expect(ProjectEnv.pythonOf('/work/pets'), contains('/work/pets/'));
      expect(ProjectEnv.pythonOf('/a'), isNot(ProjectEnv.pythonOf('/b')));
      expect(ProjectEnv.exists(root.path), isFalse);
    });

    test('sources are read from and written to the project’s uv.toml', () {
      expect(PackageSources.read(root.path).isDefault, isTrue);
      const sources = PackageSources(
        indexUrl: 'https://example.test/simple',
        extraIndexUrls: ['https://a.test/whl', 'https://b.test/whl'],
      );
      sources.write(root.path);
      final back = PackageSources.read(root.path);
      expect(back.indexUrl, 'https://example.test/simple');
      expect(back.extraIndexUrls, ['https://a.test/whl', 'https://b.test/whl']);
      expect(File(ProjectEnv.settingsFileOf(root.path)).existsSync(), isTrue);
    });

    test(
      'writing sources keeps the rest of the file, and clearing removes them',
      () {
        final file = File(ProjectEnv.settingsFileOf(root.path))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            '# mine\n'
            'python-preference = "only-managed"\n'
            'index-url = "https://old.test/simple"\n'
            'extra-index-url = [\n  "https://old.test/whl",\n]\n'
            'no-cache = false\n',
          );
        const PackageSources(indexUrl: 'https://new.test/simple')
            .write(root.path);
        var text = file.readAsStringSync();
        expect(text, contains('# mine'));
        expect(text, contains('python-preference = "only-managed"'));
        expect(text, contains('no-cache = false'));
        expect(text, contains('index-url = "https://new.test/simple"'));
        expect(text, isNot(contains('old.test')));
        expect(text, isNot(contains('extra-index-url')));

        const PackageSources().write(root.path);
        text = file.readAsStringSync();
        expect(text, isNot(contains('index-url')));
        expect(text, contains('# mine'));
      },
    );

    test('an address must be a web address', () {
      for (final good in [
        '',
        'https://pypi.org/simple',
        'http://localhost:8080/simple',
      ]) {
        expect(PackageSources.problemWith(good), isNull, reason: good);
      }
      for (final bad in [
        'http://example.test/simple',
        'file:///etc/passwd',
        'ftp://x/y',
        'not a url',
        'https://x.test/"; rm -rf',
        '/local/path',
      ]) {
        expect(PackageSources.problemWith(bad), isNotNull, reason: bad);
      }
    });
  });

  group('names and requirements', () {
    test('what can be added is a name with an optional version', () {
      for (final good in [
        'pandas',
        'numpy>=1.26',
        'scikit-learn[extra]>=1.4,<2',
        'Pillow==10.*',
        'a.b_c-d',
      ]) {
        expect(isRequirement(good), isTrue, reason: good);
      }
      for (final bad in [
        '',
        ' ',
        '-r requirements.txt',
        '--index-url=http://x',
        'pkg @ https://x/y.zip',
        'git+https://github.com/a/b',
        '../local',
        'a b',
        "pkg; os_name == 'nt'",
        'torch>=',
      ]) {
        expect(isRequirement(bad), isFalse, reason: bad);
      }
    });

    test('names are compared the way PyPI does', () {
      expect(normalisedName('Scikit_Learn'), 'scikit-learn');
      expect(requirementName('Foo.Bar[extra]>=1'), 'foo-bar');
      expect(requirementName(' numpy>=2'), 'numpy');
    });
  });

  group('the controller', () {
    test('reads an environment that is not there yet', () async {
      backend.scripts[envList] = (_) => Stream.value(
        done({
          'ready': false,
          'python': '',
          'python_version': '',
          'packages': [],
        }),
      );
      await packages.load(project);
      final state = packages.of(project);
      expect(state.loaded, isTrue);
      expect(state.ready, isFalse);
      expect(backend.of(envList).single['project'], root.path);
    });

    test(
      'creates it, with the extras asked for, and shows what is in it',
      () async {
        backend.scripts[envSync] = (_) => Stream.fromIterable([
          const TaskUpdate(log: 'Getting Python 3.12…'),
          const TaskUpdate(progress: 0.5),
          done({
            'ready': true,
            'python': '/p/.venv/bin/python',
            'python_version': '3.12.9',
            'packages': [
              package('numpy', '2.0', direct: true),
              package('six', '1.17'),
            ],
          }),
        ]);
        expect(await packages.create(project, extras: ['torch']), isTrue);
        final state = packages.of(project);
        expect(state.ready, isTrue);
        expect(state.pythonVersion, '3.12.9');
        expect(state.packages.map((e) => e.name), ['numpy', 'six']);
        expect(state.isDirect('NumPy'), isTrue);
        expect(state.isInstalled('SIX'), isTrue);
        expect(state.isDirect('six'), isFalse);
        expect(state.busy, isNull);
        final config = backend.of(envSync).single;
        expect(config['packages'], ['torch']);
        expect(config['project'], root.path);
        // The downloaded Pythons are shared; the packages are not.
        expect(config['python_dir'], p.join(root.path, 'pythons'));
      },
    );

    test(
      'adds and removes by name, and says kernels have the old packages',
      () async {
        packages.of(project).ready = true;
        backend.scripts[envAdd] = (config) => Stream.value(
          done({
            'ready': true,
            'python': '/p/python',
            'python_version': '3.12.9',
            'packages': [package('six', '1.17', direct: true)],
          }),
        );
        expect(await packages.add(project, ['six>=1.16']), isTrue);
        expect(backend.of(envAdd).single['requirements'], ['six>=1.16']);
        expect(packages.of(project).isDirect('six'), isTrue);
        expect(packages.of(project).kernelsStale, isTrue);

        packages.kernelsRestarted(project);
        expect(packages.of(project).kernelsStale, isFalse);
        backend.scripts[envRemove] = (_) => Stream.value(
          done({
            'ready': true,
            'python': '/p/python',
            'python_version': '',
            'packages': [],
          }),
        );
        expect(await packages.remove(project, ['six']), isTrue);
        expect(backend.of(envRemove).single['names'], ['six']);
        expect(packages.of(project).packages, isEmpty);
        expect(packages.of(project).kernelsStale, isTrue);
      },
    );

    test('a failure is shown and leaves what was there', () async {
      packages.of(project)
        ..ready = true
        ..packages = [const InstalledPackage('numpy', '2.0', direct: true)];
      backend.scripts[envAdd] = (_) => Stream.value(
        const TaskUpdate(
          status: TaskStatus.failed,
          error:
              'No solution found: nope was not found in the package registry.',
        ),
      );
      expect(await packages.add(project, ['nope']), isFalse);
      final state = packages.of(project);
      expect(state.error, contains('was not found in the package registry'));
      expect(state.packages.single.name, 'numpy');
      expect(state.busy, isNull);
      expect(state.kernelsStale, isFalse);
    });

    test('one change at a time, and a change can be cancelled', () async {
      final gate = StreamController<TaskUpdate>();
      backend.scripts[envAdd] = (_) => gate.stream;
      final first = packages.add(project, ['six']);
      await Future<void>.delayed(Duration.zero);
      expect(packages.of(project).busy, 'Adding six');
      expect(
        await packages.add(project, ['other']),
        isFalse,
      ); // refused, not queued
      expect(backend.of(envAdd), hasLength(1));
      await packages.cancel(project);
      expect(backend.cancelled, hasLength(1));
      gate.add(const TaskUpdate(status: TaskStatus.cancelled));
      await gate.close();
      expect(await first, isFalse);
      expect(packages.of(project).error, 'Cancelled.');
    });

    test(
      'the latest search wins, and a short one clears the results',
      () async {
        final slow = Completer<void>();
        backend.scripts[envSearch] = (config) async* {
          if (config['query'] == 'slow') await slow.future;
          yield done({
            'results': [
              {
                'name': config['query'],
                'summary': 's',
                'version': '1',
                'source': 'pypi',
              },
            ],
            'note': '',
          });
        };
        final early = packages.search(project, 'slow');
        await Future<void>.delayed(Duration.zero);
        await packages.search(project, 'fast');
        slow.complete();
        await early;
        final state = packages.of(project);
        expect(state.results.single.name, 'fast');
        expect(state.searchedFor, 'fast');
        expect(state.searching, isFalse);
        await packages.search(project, 'x');
        expect(state.results, isEmpty);
      },
    );

    test('a failed search says why', () async {
      backend.scripts[envSearch] = (_) => Stream.value(
        const TaskUpdate(status: TaskStatus.failed, error: 'bad query'),
      );
      await packages.search(project, 'pandas');
      expect(packages.of(project).searchNote, 'bad query');
      expect(packages.of(project).results, isEmpty);
    });

    test('projects have separate states', () async {
      final other = Project(
        id: 'q',
        name: 'Other',
        rootPath: '/elsewhere',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      packages.of(project).ready = true;
      expect(packages.of(other).ready, isFalse);
    });
  });

  group('the screen', () {
    Future<void> pumpView(
      WidgetTester tester, {
      String? otherPython,
      Future<void> Function()? restart,
    }) async {
      tester.view.physicalSize = const Size(1100, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          PackagesView(
            packages: packages,
            project: project,
            otherPython: otherPython,
            onRestartKernels: restart,
            searchDelay: Duration.zero,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void listing(List<Map<String, Object?>> installed, {bool ready = true}) {
      backend.scripts[envList] = (_) => Stream.value(
        done({
          'ready': ready,
          'python': ready ? '/p/python' : '',
          'python_version': ready ? '3.12.9' : '',
          'packages': installed,
        }),
      );
    }

    testWidgets('with no environment it offers to create the project’s own', (
      tester,
    ) async {
      listing([], ready: false);
      backend.scripts[envSync] = (_) => Stream.value(
        done({
          'ready': true,
          'python': '/p/python',
          'python_version': '3.12.9',
          'packages': [package('numpy', '2.0', direct: true)],
        }),
      );
      await pumpView(tester);
      expect(find.text('No environment'), findsOneWidget);
      expect(
        find.textContaining('Each project has its own Python'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('packages-search')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('extra-torch')));
      await tester.tap(find.byKey(const ValueKey('extra-scipy')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('packages-create')));
      await tester.pumpAndSettle();
      expect(backend.of(envSync).single['packages'], ['torch', 'scipy']);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.byKey(const ValueKey('packages-search')), findsOneWidget);
    });

    testWidgets(
      'lists what the project asked for first, and what only supports it',
      (tester) async {
        listing([
          package('ipykernel', '6.29', direct: true),
          package('numpy', '2.0', direct: true),
          package('six', '1.17'),
        ]);
        await pumpView(tester);
        expect(find.text('3 packages · 2 added by you'), findsOneWidget);
        expect(find.textContaining('Python 3.12.9'), findsOneWidget);
        // The project can remove what it added, except what notebooks need.
        expect(find.byKey(const ValueKey('remove-numpy')), findsOneWidget);
        expect(find.byKey(const ValueKey('remove-ipykernel')), findsNothing);
        expect(find.text('needed for notebooks'), findsOneWidget);
        expect(find.byKey(const ValueKey('remove-six')), findsNothing);
        expect(find.text('needed by another package'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('packages-filter')),
          'num',
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('installed-numpy')), findsOneWidget);
        expect(find.byKey(const ValueKey('installed-six')), findsNothing);
      },
    );

    testWidgets('removing a package asks the worker to', (tester) async {
      listing([package('numpy', '2.0', direct: true)]);
      backend.scripts[envRemove] = (_) => Stream.value(
        done({
          'ready': true,
          'python': '/p/python',
          'python_version': '3.12.9',
          'packages': [],
        }),
      );
      await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('remove-numpy')));
      await tester.pumpAndSettle();
      expect(backend.of(envRemove).single['names'], ['numpy']);
      expect(find.text('Nothing installed.'), findsOneWidget);
    });

    testWidgets('searching suggests packages that can be added', (
      tester,
    ) async {
      listing([package('numpy', '2.0', direct: true)]);
      backend.scripts[envSearch] = (_) => Stream.value(
        done({
          'results': [
            {
              'name': 'pandas',
              'version': '2.2',
              'summary': 'Tables',
              'source': 'pypi',
            },
            {
              'name': 'numpy',
              'version': '',
              'summary': 'Arrays',
              'source': 'popular',
            },
          ],
          'note': '',
        }),
      );
      backend.scripts[envAdd] = (_) => Stream.value(
        done({
          'ready': true,
          'python': '/p/python',
          'python_version': '3.12.9',
          'packages': [
            package('numpy', '2.0', direct: true),
            package('pandas', '2.2', direct: true),
          ],
        }),
      );
      await pumpView(tester);
      await tester.enterText(
        find.byKey(const ValueKey('packages-search')),
        'pandas',
      );
      await tester.pumpAndSettle();
      expect(find.text('Tables'), findsOneWidget);
      expect(find.text('2.2'), findsOneWidget);
      // numpy is there already, so it says so instead of offering it.
      expect(find.text('Added'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('add-pandas')),
          matching: find.text('Add'),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.of(envAdd).single['requirements'], ['pandas']);
      expect(find.byKey(const ValueKey('installed-pandas')), findsOneWidget);
    });

    testWidgets('a requirement with a version can be added exactly', (
      tester,
    ) async {
      listing([]);
      backend.scripts[envSearch] = (_) =>
          Stream.value(done({'results': [], 'note': ''}));
      await pumpView(tester);
      await tester.enterText(
        find.byKey(const ValueKey('packages-search')),
        'torch>=2.3,<3',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('add-typed')),
          matching: find.text('Add'),
        ),
      );
      await tester.pumpAndSettle();
      expect(backend.of(envAdd).single['requirements'], ['torch>=2.3,<3']);
    });

    testWidgets('something that is not a requirement cannot be added', (
      tester,
    ) async {
      listing([]);
      backend.scripts[envSearch] = (_) => Stream.value(
        done({'results': [], 'note': 'No package with that name.'}),
      );
      await pumpView(tester);
      await tester.enterText(
        find.byKey(const ValueKey('packages-search')),
        'git+https://x/y',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('add-typed')), findsNothing);
    });

    testWidgets('a change shows its progress and offers to cancel', (
      tester,
    ) async {
      listing([package('numpy', '2.0', direct: true)]);
      final gate = StreamController<TaskUpdate>();
      backend.scripts[envRemove] = (_) => gate.stream;
      await pumpView(tester);
      final removing = packages.remove(project, ['numpy']);
      await tester.pump();
      gate
        ..add(const TaskUpdate(log: 'Removing numpy'))
        ..add(const TaskUpdate(progress: 0.4));
      await tester.pump();
      expect(find.text('Removing numpy…'), findsOneWidget);
      expect(find.byKey(const ValueKey('packages-progress')), findsOneWidget);
      expect(find.text('Working'), findsOneWidget);
      // Nothing else can be changed meanwhile.
      expect(
        tester.widget<Btn>(find.byKey(const ValueKey('packages-sync'))).onClick,
        isNull,
      );
      // The cancel button is there; the controller's own test covers what it does.
      expect(find.byKey(const ValueKey('packages-cancel')), findsOneWidget);
      unawaited(gate.close());
      await tester.pump();
      expect(await removing, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('after a change it offers to restart the running kernels', (
      tester,
    ) async {
      listing([package('numpy', '2.0', direct: true)]);
      backend.scripts[envRemove] = (_) => Stream.value(
        done({
          'ready': true,
          'python': '/p/python',
          'python_version': '3.12.9',
          'packages': [],
        }),
      );
      var restarted = 0;
      await pumpView(tester, restart: () async => restarted++);
      expect(
        find.byKey(const ValueKey('packages-restart-kernels')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('remove-numpy')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('still have the old packages'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('packages-restart-kernels')));
      await tester.pumpAndSettle();
      expect(restarted, 1);
      expect(
        find.byKey(const ValueKey('packages-restart-kernels')),
        findsNothing,
      );
    });

    testWidgets('says when notebooks use a Python the user chose instead', (
      tester,
    ) async {
      listing([]);
      await pumpView(tester, otherPython: '/usr/local/bin/python3');
      expect(find.textContaining('/usr/local/bin/python3'), findsOneWidget);
      expect(
        find.textContaining('instead of this environment'),
        findsOneWidget,
      );
    });

    testWidgets('package sources are edited in the project’s own uv.toml', (
      tester,
    ) async {
      listing([]);
      await pumpView(tester);
      await tester.tap(find.byKey(const ValueKey('packages-sources')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('sources-index')),
        'http://not-local.test/simple',
      );
      await tester.tap(find.byKey(const ValueKey('sources-save')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('https://'),
        findsWidgets,
      ); // the problem is shown
      expect(File(ProjectEnv.settingsFileOf(root.path)).existsSync(), isFalse);

      await tester.enterText(
        find.byKey(const ValueKey('sources-index')),
        'https://mirror.test/simple',
      );
      await tester.enterText(
        find.byKey(const ValueKey('sources-extra')),
        'https://download.pytorch.org/whl/cpu\n\n https://b.test/whl ',
      );
      await tester.tap(find.byKey(const ValueKey('sources-save')));
      await tester.pumpAndSettle();
      final saved = PackageSources.read(root.path);
      expect(saved.indexUrl, 'https://mirror.test/simple');
      expect(saved.extraIndexUrls, [
        'https://download.pytorch.org/whl/cpu',
        'https://b.test/whl',
      ]);
    });
  });
}
