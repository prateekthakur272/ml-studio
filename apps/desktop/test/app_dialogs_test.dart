import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/features/dialogs/app_dialogs.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/settings/preferences_sections.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/utils/app_config.dart';
import 'package:ml_studio_desktop/utils/app_metadata.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  setUp(() => AppMetadata.debugSet(version: '1.0.0', build: '1'));
  tearDown(AppMetadata.reset);

  Future<void> pumpApp(
    WidgetTester tester,
    FakeServices fake, {
    Size size = const Size(1280, 800),
    ProjectsController? projects,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = quietLog();
    final worker = WorkerManager(null);
    final controller = projects ?? ProjectsController(MemoryProjects(), log);
    await controller.load();
    await tester.pumpWidget(
      MlStudioApp(
        projects: controller,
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

  group('Developer dialog', () {
    testWidgets('opens from the status bar and links to the project', (
      tester,
    ) async {
      final fake = FakeServices();
      await pumpApp(tester, fake);

      await tester.tap(find.byKey(const ValueKey('developer')));
      await tester.pumpAndSettle();
      expect(find.text('Developer'), findsWidgets);
      expect(find.text(AppConfig.vendor), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);

      await tester.tap(find.text('Source code'));
      await tester.tap(find.text('Releases & notes'));
      await tester.tap(find.text('@${AppConfig.developerHandle}'));
      await tester.tap(find.text('Report an issue'));
      expect(fake.opened[0], AppConfig.repository);
      expect(fake.opened[1], AppConfig.releasesUrl);
      expect(fake.opened[2], AppConfig.developerUrl);
      final issue = Uri.parse(fake.opened[3]);
      expect(issue.toString(), startsWith(AppConfig.issuesUrl));
      expect(issue.queryParameters['body'], contains('ML Studio 1.0.0+1'));
      // Only the version and the operating system, nothing about the user.
      expect(issue.queryParameters['body'], isNot(contains('/Users')));

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Source code'), findsNothing);
    });

    testWidgets('copies a link and says so briefly', (tester) async {
      final fake = FakeServices();
      await pumpApp(tester, fake);
      await tester.tap(find.byKey(const ValueKey('developer')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Copy').first);
      await tester.pump();
      expect(fake.copied, [AppConfig.repository]);
      expect(find.text('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Copied'), findsNothing);
    });
  });

  group('status bar buttons', () {
    testWidgets('About shows the version and copies app info', (tester) async {
      final fake = FakeServices();
      await pumpApp(tester, fake);
      await tester.tap(find.byKey(const ValueKey('about')));
      await tester.pumpAndSettle();
      expect(find.text('About ML Studio'), findsWidgets);
      expect(find.text('ML Studio 1.0.0+1'), findsOneWidget);
      await tester.tap(find.text('Copy app info'));
      expect(fake.copied.single, contains('ML Studio 1.0.0+1'));
      expect(fake.copied.single, contains('OS:'));
    });

    testWidgets('report-issue opens the issue form', (tester) async {
      final fake = FakeServices();
      await pumpApp(tester, fake);
      await tester.tap(find.byKey(const ValueKey('report-issue')));
      expect(fake.opened.single, startsWith(AppConfig.issuesUrl));
    });

    testWidgets('right-click on Developer offers the project links', (
      tester,
    ) async {
      final fake = FakeServices();
      await pumpApp(tester, fake);
      await tester.tap(
        find.byKey(const ValueKey('developer')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Releases & changelog'), findsOneWidget);
      await tester.tap(find.text('Releases & changelog'));
      await tester.pumpAndSettle();
      expect(fake.opened.single, AppConfig.releasesUrl);

      await tester.tap(
        find.byKey(const ValueKey('developer')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Developer…'));
      await tester.pumpAndSettle();
      expect(find.text('Source code'), findsOneWidget);
    });

    testWidgets('the download icon appears only while an update is known', (
      tester,
    ) async {
      final fake = FakeServices(clientFactory: releaseClient('v1.5.0'));
      await pumpApp(tester, fake);
      expect(find.byKey(const ValueKey('update-available')), findsNothing);

      await tester.runAsync(fake.services.updates.check);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('update-available')), findsOneWidget);
      expect(
        find.byTooltip('Update available: 1.5.0 — click to view'),
        findsOneWidget,
      );
    });
  });

  group('update dialog', () {
    testWidgets('Later remembers the version; Download opens releases', (
      tester,
    ) async {
      final fake = FakeServices(clientFactory: releaseClient('v1.5.0'));
      await pumpApp(tester, fake);
      await tester.runAsync(fake.services.updates.check);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('update-available')));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.5.0 is now available'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(fake.preferences.state.dismissedUpdateVersion, '1.5.0');
      expect(fake.opened, isEmpty);

      await tester.tap(find.byKey(const ValueKey('update-available')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download 1.5.0'));
      await tester.pumpAndSettle();
      expect(fake.opened.single, AppConfig.releasesUrl);
    });

    testWidgets('a manual check reports up to date and failures', (
      tester,
    ) async {
      final upToDate = FakeServices(clientFactory: releaseClient('v1.0.0'));
      await pumpApp(tester, upToDate);
      await tester.tap(find.byKey(const ValueKey('developer')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        // Open the manual check as the menu bar and Settings do.
        final context = upToDate.services.navigatorKey.currentContext!;
        AppDialogs.update(context);
      });
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.text('ML Studio is up to date'), findsOneWidget);
      expect(find.textContaining('(1.0.0)'), findsOneWidget);
    });

    testWidgets('offline shows why, without a download button', (tester) async {
      final fake = FakeServices(); // offline by default
      await pumpApp(tester, fake);
      await tester.runAsync(fake.services.updates.check);
      await tester.pumpAndSettle();
      expect(fake.services.updates.error, 'no connection to GitHub');
      expect(find.byKey(const ValueKey('update-available')), findsNothing);
    });
  });

  group('Settings', () {
    testWidgets('toggles are saved and the update disclosure is shown', (
      tester,
    ) async {
      final fake = FakeServices(
        preferences: Preferences.inMemory(settings: const AppSettings()),
      );
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        withServices(
          fake,
          const SingleChildScrollView(child: PreferencesSections()),
        ),
      );

      expect(find.textContaining('Contacts github.com once'), findsOneWidget);
      expect(
        find.textContaining('Only the app name and version'),
        findsOneWidget,
      );
      expect(find.text('ML Studio 1.0.0+1'), findsOneWidget);

      final updates = find.bySemanticsLabel('Check for updates at launch');
      await tester.tap(
        find.descendant(of: updates, matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(fake.preferences.settings.checkForUpdatesOnLaunch, isFalse);

      final reopen = find.bySemanticsLabel('Reopen the last project');
      await tester.tap(
        find.descendant(of: reopen, matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(fake.preferences.settings.reopenLastProject, isFalse);
    });
  });

  group('layout persistence', () {
    testWidgets('panel visibility and size are remembered and restored', (
      tester,
    ) async {
      final repository = MemoryProjects();
      await repository.create(name: 'Demo', rootPath: '/work');
      final projects = ProjectsController(repository, quietLog());
      await projects.load();
      await projects.open('p0');

      final fake = FakeServices(
        preferences: Preferences.inMemory(
          settings: const AppSettings(),
          state: const UiState(leftWidth: 300, showBottom: true),
        ),
      );
      await pumpApp(tester, fake, projects: projects);
      // Restored from the saved state.
      expect(fake.preferences.state.leftWidth, 300);
      expect(fake.preferences.state.showBottom, isTrue);

      await tester.tap(find.byTooltip('Hide Explorer'));
      await tester.pumpAndSettle();
      expect(fake.preferences.state.showLeft, isFalse);
      expect(fake.preferences.state.leftWidth, 300);
    });
  });
}
