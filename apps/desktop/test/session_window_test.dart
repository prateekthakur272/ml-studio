import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/app/window_persistence.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/projects/session_tracker.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SessionTracker', () {
    late MemoryProjects repository;
    late ProjectsController projects;
    late Preferences prefs;

    setUp(() async {
      repository = MemoryProjects();
      projects = ProjectsController(repository, quietLog());
      prefs = Preferences.inMemory(settings: const AppSettings());
      await repository.create(name: 'One', rootPath: '/a');
      await repository.create(name: 'Two', rootPath: '/b');
      await projects.load();
    });

    test('remembers the open project and reopens it next time', () async {
      final tracker = SessionTracker(projects, prefs)..start();
      await projects.open('p1');
      expect(prefs.state.lastProjectId, 'p1');

      final next = ProjectsController(repository, quietLog());
      await next.load();
      await SessionTracker(next, prefs).restore();
      expect(next.activeProject?.name, 'Two');
      tracker.dispose();
    });

    test('returning to the start screen means nothing is reopened', () async {
      SessionTracker(projects, prefs).start();
      await projects.open('p0');
      projects.closeActive();
      expect(prefs.state.lastProjectId, isNull);

      await SessionTracker(projects, prefs).restore();
      expect(projects.activeProject, isNull);
    });

    test('showing Settings does not forget the project', () async {
      SessionTracker(projects, prefs).start();
      await projects.open('p0');
      projects.show(settingsTab);
      expect(prefs.state.lastProjectId, 'p0');
    });

    test('respects the setting and a project that no longer exists', () async {
      prefs.updateState((s) => s.copyWith(lastProjectId: () => 'p0'));
      prefs.updateSettings((s) => s.copyWith(reopenLastProject: false));
      await SessionTracker(projects, prefs).restore();
      expect(projects.activeProject, isNull);

      prefs.updateSettings((s) => s.copyWith(reopenLastProject: true));
      prefs.updateState((s) => s.copyWith(lastProjectId: () => 'deleted'));
      await SessionTracker(projects, prefs).restore();
      expect(projects.activeProject, isNull);
    });
  });

  group('WindowPersistence', () {
    const channel = MethodChannel('ml_studio/window');
    const codec = StandardMethodCodec();
    late List<MethodCall> calls;
    late bool accept;

    setUp(() {
      calls = [];
      accept = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'setWindowFrame' ? accept : null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<void> platformMoves(Map<String, double> frame) async {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall('frameChanged', frame)),
            (_) {},
          );
    }

    test('restores the saved frame, then saves moves after a pause', () async {
      final prefs = Preferences.inMemory(
        state: const UiState(window: WindowFrame(40, 50, 1000, 700)),
      );
      final persistence = WindowPersistence(
        const DesktopWindowController(nativeChrome: true),
        prefs,
        null,
        const Duration(milliseconds: 30),
      );
      await persistence.start();
      final restore = calls.singleWhere((c) => c.method == 'setWindowFrame');
      expect(restore.arguments, {
        'x': 40.0,
        'y': 50.0,
        'width': 1000.0,
        'height': 700.0,
      });

      await platformMoves({'x': 1, 'y': 2, 'width': 900, 'height': 600});
      await platformMoves({'x': 5, 'y': 6, 'width': 910, 'height': 610});
      expect(prefs.state.window, const WindowFrame(40, 50, 1000, 700));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(prefs.state.window, const WindowFrame(5, 6, 910, 610));
      persistence.dispose();
    });

    test('a frame the platform refuses is skipped, not retried', () async {
      accept = false;
      final prefs = Preferences.inMemory(
        state: const UiState(window: WindowFrame(9000, 9000, 1000, 700)),
      );
      final persistence = WindowPersistence(
        const DesktopWindowController(nativeChrome: true),
        prefs,
      );
      await persistence.start();
      expect(calls.where((c) => c.method == 'setWindowFrame'), hasLength(1));
      persistence.dispose();
    });

    test('does nothing where the window is not managed natively', () async {
      final prefs = Preferences.inMemory(
        state: const UiState(window: WindowFrame(1, 1, 1000, 700)),
      );
      final persistence = WindowPersistence(
        const DesktopWindowController(nativeChrome: false),
        prefs,
      );
      await persistence.start();
      expect(calls, isEmpty);
      persistence.dispose();
    });
  });
}
