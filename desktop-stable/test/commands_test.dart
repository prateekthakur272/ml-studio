import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/commands/app_command.dart';
import 'package:ml_studio_desktop/app/commands/command_host.dart';
import 'package:ml_studio_desktop/app/commands/command_palette.dart';
import 'package:ml_studio_desktop/app/commands/command_shortcut.dart';
import 'package:ml_studio_desktop/app/commands/edit_intents.dart';
import 'package:ml_studio_desktop/app/commands/menu_model.dart';
import 'package:ml_studio_desktop/app/commands/native_menu_bar.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/dialogs/shortcuts_dialog.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/utils/app_config.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

/// Runs a widget test as if on Windows. The override must be cleared inside
/// the test: the framework checks it before group tear-downs run.
void windowsTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  group('shortcuts', () {
    test('labels use ⌘ symbols on macOS and Ctrl+ elsewhere', () {
      final shortcut = CommandShortcut(
        LogicalKeyboardKey.keyB,
        shift: true,
        alt: true,
      );
      expect(shortcut.label(isMac: true), '⌥⇧⌘B');
      expect(shortcut.label(isMac: false), 'Ctrl+Alt+Shift+B');
      expect(
        CommandShortcut(LogicalKeyboardKey.comma).label(isMac: true),
        '⌘,',
      );
    });

    test('the primary key is Meta on macOS and Control elsewhere', () {
      final mac = CommandShortcut(LogicalKeyboardKey.keyK)
          .activator(isMac: true);
      final other = CommandShortcut(LogicalKeyboardKey.keyK)
          .activator(isMac: false);
      expect([mac.meta, mac.control], [true, false]);
      expect([other.meta, other.control], [false, true]);
    });

    test('no two commands share a shortcut', () {
      final seen = <String, String>{};
      for (final spec in kCommandSpecs) {
        final label = spec.shortcut?.label(isMac: false);
        if (label == null) continue;
        expect(seen[label], isNull, reason: '${spec.id} and ${seen[label]}');
        seen[label] = spec.id;
      }
    });

    test('every menu entry names a known command', () {
      void check(List<MenuItemSpec> items) {
        for (final item in items) {
          switch (item) {
            case MenuCommand(:final id):
              expect(kCommandsById.containsKey(id), isTrue, reason: id);
            case MenuSubmenu(:final items):
              check(items);
            case MenuDivider():
              break;
          }
        }
      }

      for (final menu in [...kMacMenus, ...kWindowMenus]) {
        check(menu.items);
      }
      check(kMacHelpItems);
    });
  });

  group('CommandHost', () {
    test('a command runs only while something handles it', () {
      final host = CommandHost();
      var runs = 0;
      expect(host.isEnabled(Cmd.about), isFalse);
      expect(host.run(Cmd.about), isFalse);

      final remove = host.register(Cmd.about, () => runs++);
      expect(host.run(Cmd.about), isTrue);
      expect(runs, 1);
      remove();
      expect(host.isEnabled(Cmd.about), isFalse);
    });

    test('listeners are never notified synchronously, so mid-build registration is safe', () async {
      final host = CommandHost();
      var notified = 0;
      host.addListener(() => notified++);

      final remove = host.register(Cmd.about, () {});
      host.register(Cmd.settings, () {});
      expect(notified, 0, reason: 'a build may still be running');

      await Future<void>.value();
      expect(notified, 1, reason: 'one notification for the whole batch');

      remove();
      expect(notified, 1);
      await Future<void>.value();
      expect(notified, 2);
    });

    testWidgets(
      'registering while a menu listener is mounted does not rebuild it mid-build',
      (tester) async {
        final host = CommandHost();
        await tester.pumpWidget(
          ListenableBuilder(
            listenable: host,
            builder: (context, _) => _Registrar(host: host),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(host.isEnabled(Cmd.about), isTrue);
      },
    );

    test('an old registration cannot remove a newer one', () {
      final host = CommandHost();
      final removeFirst = host.register(Cmd.settings, () {});
      var second = 0;
      host.register(Cmd.settings, () => second++);
      removeFirst();
      expect(host.run(Cmd.settings), isTrue);
      expect(second, 1);
    });

    test('registerAll removes everything it added', () {
      final host = CommandHost();
      final remove = host.registerAll({
        Cmd.toggleExplorer: () {},
        Cmd.togglePanel: () {},
      });
      expect(host.isEnabled(Cmd.togglePanel), isTrue);
      remove();
      expect(host.isEnabled(Cmd.toggleExplorer), isFalse);
      expect(host.isEnabled(Cmd.togglePanel), isFalse);
    });
  });

  group('palette ranking', () {
    PaletteEntry entry(
      String title, {
      String subtitle = '',
      String category = 'View',
    }) => PaletteEntry(
      title: title,
      subtitle: subtitle,
      category: category,
      icon: Icons.add,
      run: () {},
    );

    test('fuzzy matching favours consecutive and word-start letters', () {
      expect(
        fuzzyScore('tog', 'Toggle Explorer'),
        greaterThan(fuzzyScore('tog', 'Settings to go')),
      );
      expect(fuzzyScore('xyz', 'Toggle Explorer'), -1);
      expect(fuzzyScore('', 'anything'), 0);
    });

    test('a title match outranks a description match', () {
      final ranked = rankEntries([
        entry('Other', subtitle: 'restart the thing'),
        entry('Restart Worker'),
      ], 'restart');
      expect(ranked.first.title, 'Restart Worker');
    });

    test('no query keeps every entry, in menu order', () {
      final ranked = rankEntries([
        entry('Help thing', category: 'Help'),
        entry('File thing', category: 'File'),
      ], '');
      expect(ranked.map((e) => e.category), ['File', 'Help']);
    });
  });

  group('in the app', () {
    late ProjectsController projects;
    late WorkerManager worker;
    late FakeServices fake;

    Future<void> pumpApp(
      WidgetTester tester, {
      bool openProject = false,
      Size size = const Size(1280, 800),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = quietLog();
      worker = WorkerManager(null);
      final repository = MemoryProjects();
      await repository.create(name: 'Demo', rootPath: '/work/demo');
      projects = ProjectsController(repository, log);
      await projects.load();
      if (openProject) await projects.open('p0');
      fake = FakeServices();
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work',
          models: ModelsController(MemoryArtifacts(), worker, log),
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
          services: fake.services,
        ),
      );
      await tester.pumpAndSettle();
    }

    CommandHost host() => fake.services.commands;

    testWidgets('the start screen offers project commands, not panel toggles', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(host().isEnabled(Cmd.projectNew), isTrue);
      expect(host().isEnabled(Cmd.projectOpenFolder), isTrue);
      expect(host().isEnabled(Cmd.settings), isTrue);
      expect(host().isEnabled(Cmd.toggleExplorer), isFalse);
      expect(host().isEnabled(Cmd.projectClose), isFalse);
      expect(host().isEnabled(Cmd.modelImport), isFalse);
    });

    testWidgets('an open project swaps in the workspace commands', (
      tester,
    ) async {
      await pumpApp(tester, openProject: true);
      expect(host().isEnabled(Cmd.toggleExplorer), isTrue);
      expect(host().isEnabled(Cmd.modelImport), isTrue);
      expect(host().isEnabled(Cmd.projectClose), isTrue);
      expect(host().isEnabled(Cmd.projectNew), isFalse);

      projects.closeActive();
      await tester.pumpAndSettle();
      expect(host().isEnabled(Cmd.toggleExplorer), isFalse);
      expect(host().isEnabled(Cmd.projectNew), isTrue);
    });

    testWidgets('toggle commands change the workspace and the saved layout', (
      tester,
    ) async {
      await pumpApp(tester, openProject: true);
      expect(find.byTooltip('Hide Explorer'), findsOneWidget);
      host().run(Cmd.toggleExplorer);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show Explorer'), findsOneWidget);
      expect(fake.preferences.state.showLeft, isFalse);

      expect(fake.preferences.state.showBottom, isFalse);
      host().run(Cmd.togglePanel);
      await tester.pumpAndSettle();
      expect(fake.preferences.state.showBottom, isTrue);
    });

    testWidgets('Close Project returns to the start screen', (tester) async {
      await pumpApp(tester, openProject: true);
      host().run(Cmd.projectClose);
      await tester.pumpAndSettle();
      expect(projects.activeProject, isNull);
      expect(find.text('Recent Projects'), findsOneWidget);
    });

    testWidgets('worker commands follow the worker state', (tester) async {
      await pumpApp(tester);
      await worker.start(); // no Python environment: fails
      await tester.pumpAndSettle();
      expect(host().isEnabled(Cmd.workerStart), isTrue);
      expect(host().isEnabled(Cmd.workerRestart), isTrue);
      expect(host().isEnabled(Cmd.workerStop), isFalse);
      expect(host().isEnabled(Cmd.workerSelfTest), isFalse);
    });

    testWidgets('theme commands change the theme', (tester) async {
      await pumpApp(tester);
      host().run(Cmd.themeDark);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.dark,
      );
      host().run(Cmd.themeToggle);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.light,
      );
    });

    testWidgets('help commands open links and dialogs', (tester) async {
      await pumpApp(tester);
      host().run(Cmd.releaseNotes);
      host().run(Cmd.reportIssue);
      expect(fake.opened.first, AppConfig.releasesUrl);
      expect(fake.opened.last, startsWith(AppConfig.issuesUrl));

      host().run(Cmd.developer);
      await tester.pumpAndSettle();
      expect(find.text('Source code'), findsOneWidget);
    });

    group('palette', () {
      final paletteField = find.descendant(
        of: find.byType(CommandPalette),
        matching: find.byType(TextField),
      );

      testWidgets('opens, filters, runs with Enter and closes', (tester) async {
        await pumpApp(tester);
        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        expect(
          find.text('Type a command, project, or action…'),
          findsOneWidget,
        );
        // Commands that cannot run here are not offered.
        expect(find.text('Toggle Explorer'), findsNothing);
        expect(find.text('New Project…'), findsOneWidget);

        await tester.enterText(paletteField, 'demo');
        await tester.pumpAndSettle();
        expect(find.text('Open Demo'), findsOneWidget);

        await tester.enterText(paletteField, 'releas');
        await tester.pumpAndSettle();
        expect(find.text('Release Notes'), findsOneWidget);
        expect(find.text('New Project…'), findsNothing);

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('Type a command, project, or action…'), findsNothing);
        expect(fake.opened.single, AppConfig.releasesUrl);
      });

      testWidgets('arrow keys move the selection and Escape closes', (
        tester,
      ) async {
        await pumpApp(tester);
        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        await tester.enterText(paletteField, 'o');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        // The second result ran, not the first; the palette closed either way.
        expect(find.text('Type a command, project, or action…'), findsNothing);

        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Type a command, project, or action…'), findsNothing);
      });

      testWidgets('offers the open project’s own things and new commands', (
        tester,
      ) async {
        await pumpApp(tester, openProject: true);
        for (final id in [
          Cmd.projectOverview,
          Cmd.projectSettings,
          Cmd.showProject,
          Cmd.showRuns,
          Cmd.goBack,
          Cmd.tabNext,
          Cmd.shortcuts,
        ]) {
          expect(host().isEnabled(id), isTrue, reason: id);
        }
        host().run(Cmd.projectSettings);
        host().run(Cmd.tabPrevious);
        await tester.pumpAndSettle();
        host().run(Cmd.shortcuts);
        await tester.pumpAndSettle();
        expect(find.byType(ShortcutsDialog), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        await tester.enterText(paletteField, 'project settings');
        await tester.pumpAndSettle();
        expect(find.text('Project Settings…'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      });

      test('palette sources come and go', () {
        final host = CommandHost();
        final remove = host.addPaletteSource(
          () => [
            PaletteEntry(
              title: 'net.onnx',
              category: 'Models',
              icon: Icons.account_tree_rounded,
              run: () {},
            ),
          ],
        );
        expect(host.paletteItems().single.title, 'net.onnx');
        remove();
        expect(host.paletteItems(), isEmpty);
      });

      testWidgets('picking a project opens it', (tester) async {
        await pumpApp(tester);
        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        await tester.enterText(paletteField, 'demo');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Demo'));
        await tester.pumpAndSettle();
        expect(projects.activeProject?.name, 'Demo');
      });

      testWidgets('a second open request does not stack palettes', (
        tester,
      ) async {
        await pumpApp(tester);
        host().run(Cmd.palette);
        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        expect(find.byType(CommandPalette), findsOneWidget);
      });

      testWidgets('shows nothing found for a hopeless query', (tester) async {
        await pumpApp(tester);
        host().run(Cmd.palette);
        await tester.pumpAndSettle();
        await tester.enterText(paletteField, 'zzzqqq');
        await tester.pumpAndSettle();
        expect(find.text('No matching commands'), findsOneWidget);
      });
    });

    group('Windows and Linux', () {
      windowsTest('an in-window menu bar opens menus and runs commands', (
        tester,
      ) async {
        await pumpApp(tester);
        for (final label in ['File', 'Edit', 'View', 'Runtime', 'Help']) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        await tester.tap(find.text('Help'));
        await tester.pumpAndSettle();
        expect(find.text('Developer…'), findsOneWidget);
        await tester.tap(find.text('Release Notes'));
        await tester.pumpAndSettle();
        expect(fake.opened.single, AppConfig.releasesUrl);
      });

      windowsTest('unavailable commands are shown disabled and do nothing', (
        tester,
      ) async {
        await pumpApp(tester);
        await tester.tap(find.text('View'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Toggle Explorer'), warnIfMissed: false);
        await tester.pumpAndSettle();
        // Still open: a disabled item does not close the menu.
        expect(find.text('Toggle Explorer'), findsOneWidget);
      });

      windowsTest('shortcuts run commands, and Ctrl+K opens the palette', (
        tester,
      ) async {
        await pumpApp(tester, openProject: true);
        Future<void> press(LogicalKeyboardKey key, {bool alt = false}) async {
          await tester.sendKeyDownEvent(
            LogicalKeyboardKey.controlLeft,
            platform: 'windows',
          );
          if (alt) {
            await tester.sendKeyDownEvent(
              LogicalKeyboardKey.altLeft,
              platform: 'windows',
            );
          }
          await tester.sendKeyEvent(key, platform: 'windows');
          if (alt) {
            await tester.sendKeyUpEvent(
              LogicalKeyboardKey.altLeft,
              platform: 'windows',
            );
          }
          await tester.sendKeyUpEvent(
            LogicalKeyboardKey.controlLeft,
            platform: 'windows',
          );
          await tester.pumpAndSettle();
        }

        await press(LogicalKeyboardKey.keyB);
        expect(fake.preferences.state.showLeft, isFalse);
        await press(LogicalKeyboardKey.keyK);
        expect(find.byType(CommandPalette), findsOneWidget);
      });

      windowsTest('menus show Ctrl-style shortcut labels', (tester) async {
        await pumpApp(tester, openProject: true);
        await tester.tap(find.text('View'));
        await tester.pumpAndSettle();
        expect(find.text('Ctrl+B'), findsOneWidget);
        expect(find.text('Ctrl+K'), findsOneWidget);
      });
    });

    testWidgets('other platforms have no in-window bar', (tester) async {
      await pumpApp(tester);
      // The default test platform is neither Windows, Linux nor macOS.
      expect(find.text('Runtime'), findsNothing);
    });
  });

  group('native menu bar', () {
    test('has the usual macOS menus in order', () {
      final menus = buildNativeMenus(CommandHost());
      final labels = [
        for (final menu in menus)
          if (menu is PlatformMenu) menu.label,
      ];
      expect(labels, [
        AppConfig.name,
        'File',
        'Edit',
        'View',
        'Go',
        'Runtime',
        'Window',
        'Help',
      ]);
    });

    List<PlatformMenuItem> flatten(List<PlatformMenuItem> items) => [
      for (final item in items) ...[
        if (item is PlatformMenuItemGroup) ...flatten(item.members) else item,
        if (item is PlatformMenu) ...flatten(item.menus),
      ],
    ];

    PlatformMenuItem find(CommandHost host, String label) =>
        flatten(buildNativeMenus(host))
            .whereType<PlatformMenuItem>()
            .firstWhere((i) => i.label == label);

    test('commands without a handler are disabled', () {
      final host = CommandHost();
      expect(find(host, 'New Project…').onSelected, isNull);
      host.register(Cmd.projectNew, () {});
      expect(find(host, 'New Project…').onSelected, isNotNull);
    });

    test('a menu item runs its command and shows its shortcut', () {
      final host = CommandHost();
      var ran = 0;
      host.register(Cmd.togglePanel, () => ran++);
      final item = find(host, 'Toggle Tasks & Logs Panel');
      item.onSelected!();
      expect(ran, 1);
      expect(item.shortcut, isA<SingleActivator>());
      expect((item.shortcut! as SingleActivator).meta, isTrue);
    });
  });

  group('Edit actions', () {
    testWidgets('go to the focused text field', (tester) async {
      final controller = TextEditingController(text: 'hello world');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: controller, autofocus: true),
          ),
        ),
      );
      await tester.pump();
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          if (call.method == 'Clipboard.getData') return {'text': 'PASTED'};
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      dispatchEditCommand(Cmd.selectAll);
      await tester.pump();
      dispatchEditCommand(Cmd.copy);
      await tester.pump();
      expect(clipboard, 'hello world');

      dispatchEditCommand(Cmd.paste);
      await tester.pump();
      expect(controller.text, 'PASTED');
    });

    test('do nothing, safely, when nothing has focus', () {
      expect(() => dispatchEditCommand(Cmd.copy), returnsNormally);
      expect(() => dispatchEditCommand('not.a.command'), returnsNormally);
    });
  });
}

/// Registers a command from `initState`, as the start screen and workspace do.
class _Registrar extends StatefulWidget {
  const _Registrar({required this.host});

  final CommandHost host;

  @override
  State<_Registrar> createState() => _RegistrarState();
}

class _RegistrarState extends State<_Registrar> {
  @override
  void initState() {
    super.initState();
    widget.host.register(Cmd.about, () {});
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
