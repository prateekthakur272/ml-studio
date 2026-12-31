import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/features/agents/agents_controller.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';

import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/persistence/file_repositories.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

class MemoryProjects implements ProjectRepository {
  final items = <Project>[];

  @override
  Future<Project> register(String rootPath) async {
    final now = DateTime.utc(2026);
    final project = Project(
      id: 'p${items.length}',
      name: p.basename(rootPath),
      rootPath: rootPath,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    );
    items.add(project);
    return project;
  }

  @override
  Future<Project> create({
    required String name,
    required String rootPath,
  }) async {
    if (name.trim().isEmpty) {
      throw AppError(
        ErrorCode.invalidRequest,
        'Enter a project name.',
        component: 'projects',
      );
    }
    final resolvedPath = p.join(
      rootPath,
      HostProjectRepository.sanitizeSubfolderName(name),
    );
    final now = DateTime.utc(2026);
    final project = Project(
      id: 'p${items.length}',
      name: name.trim(),
      rootPath: resolvedPath,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    );
    items.add(project);
    return project;
  }

  @override
  Future<List<Project>> list() async => List.of(items);

  @override
  Future<Project> open(String id) async => items.firstWhere((p) => p.id == id);

  @override
  Future<Project> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 120) {
      throw AppError(
        ErrorCode.invalidRequest,
        'Enter a project name of 1 to 120 characters.',
        component: 'projects',
      );
    }
    final index = items.indexWhere((p) => p.id == id);
    final old = items[index];
    return items[index] = Project(
      id: old.id,
      name: trimmed,
      rootPath: old.rootPath,
      createdAt: old.createdAt,
      updatedAt: old.updatedAt,
      schemaVersion: old.schemaVersion,
    );
  }

  @override
  Future<void> delete(String id) async => items.removeWhere((p) => p.id == id);
}

class MemoryTasks implements TaskRepository {
  final saved = <String, TaskRecord>{};
  final history = <TaskStatus>[];

  @override
  Future<void> save(TaskRecord task) async {
    saved[task.id] = task;
    history.add(task.status);
  }

  @override
  Future<List<TaskRecord>> recent({String? projectId, int limit = 50}) async =>
      saved.values.toList();

  @override
  Future<int> interruptUnfinished({String? projectId}) async => 0;
}

LogStore quietLog() => LogStore();

class MemoryArtifacts implements ArtifactRepository {
  final items = <(Artifact, ModelRecord)>[];

  @override
  Future<void> add(Artifact artifact, ModelRecord model) async =>
      items.add((artifact, model));

  @override
  Future<List<(Artifact, ModelRecord)>> list(String projectId) async => [
    for (final item in items)
      if (item.$1.projectId == projectId) item,
  ];

  @override
  Future<void> remove(String projectId, String artifactId) async =>
      items.removeWhere((i) => i.$1.id == artifactId);

  @override
  Future<void> rename(
    String projectId,
    String artifactId,
    String displayName,
  ) async {
    final index = items.indexWhere((i) => i.$1.id == artifactId);
    final (a, model) = items[index];
    items[index] = (
      Artifact(
        id: a.id,
        projectId: a.projectId,
        displayName: displayName,
        uri: a.uri,
        format: a.format,
        artifactKind: a.artifactKind,
        sizeBytes: a.sizeBytes,
        checksum: a.checksum,
        createdAt: a.createdAt,
        availabilityStatus: a.availabilityStatus,
      ),
      model,
    );
  }
}

/// Services for tests: in-memory preferences, links recorded instead of
/// opened, and an update checker backed by [handler] (default: offline).
class FakeServices {
  FakeServices({
    Preferences? preferences,
    http.Client Function()? clientFactory,
    String version = '1.0.0',
    AgentsController? agents,
  }) : preferences = preferences ?? Preferences.inMemory() {
    services = AppServices(
      agents: agents,
      preferences: this.preferences,
      updates: UpdateController(
        checker: UpdateChecker(
          clientFactory:
              clientFactory ??
              () => MockClient((_) async => throw const SocketException('x')),
        ),
        preferences: this.preferences,
        currentVersion: () => version,
      ),
      openUrl: (url) async {
        opened.add(url);
        return true;
      },
      copyText: (text) async => copied.add(text),
    );
  }

  final Preferences preferences;
  late final AppServices services;
  final opened = <String>[];
  final copied = <String>[];
}

/// A release redirect the way GitHub answers `/releases/latest`.
http.Client Function() releaseClient(String? tag) =>
    () => MockClient((request) async {
      final location = tag == null
          ? 'https://github.com/o/r/releases'
          : 'https://github.com/o/r/releases/tag/$tag';
      return http.Response('', 302, headers: {'location': location});
    });

/// Hosts [child] with the app's theme scope and services.
Widget withServices(FakeServices fake, Widget child) => AppServicesScope(
  services: fake.services,
  child: MaterialApp(
    navigatorKey: fake.services.navigatorKey,
    home: Scaffold(body: child),
  ),
);

/// Closes the tab shown by [pill]: the close button of a tab is there for the chosen tab and the one under the pointer,
/// so the pointer goes over it first.
Future<void> closeTabOf(WidgetTester tester, Finder pill) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(pill));
  await tester.pump();
  await tester.tap(
    find.descendant(of: pill, matching: find.byTooltip('Close tab')),
  );
  await mouse.removePointer();
  await tester.pumpAndSettle();
}

/// The last tab of the strip.
Finder lastTab() => find.byWidgetPredicate((w) {
  final key = w.key;
  if (key is! ValueKey) return false;
  final name = '${key.value}';
  return name.startsWith('tab-') && name != 'tab-list';
}).last;
