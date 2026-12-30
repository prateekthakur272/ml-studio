import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/persistence/project_folder.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/project_editor.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

void main() {
  late Directory root;
  late Project project;
  late MemoryArtifacts artifacts;
  late ModelsController models;
  late List<String> calls;
  late List<Map<String, Object?>> written;
  var deleted = 0;
  var opened = 0;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mls-editor');
    File('${root.path}/projectspec.json').writeAsStringSync(
      jsonEncode({
        'version': 1,
        'name': 'Pets',
        'description': 'Dogs and cats',
      }),
    );
    final now = DateTime.utc(2026);
    project = Project(
      id: 'p1',
      name: 'Pets',
      rootPath: root.path,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    );
    artifacts = MemoryArtifacts();
    for (final (id, kind) in [('a1', 'complete'), ('a2', 'weights_only')]) {
      artifacts.items.add((
        Artifact(
          id: id,
          projectId: 'p1',
          displayName: id == 'a1' ? 'resnet.onnx' : 'best.pt',
          uri: 'file://${root.path}/artifacts/models/$id',
          format: 'onnx',
          artifactKind: kind,
          sizeBytes: 2048,
          createdAt: now,
          availabilityStatus: 'available',
        ),
        ModelRecord(
          id: 'm$id',
          projectId: 'p1',
          artifactId: id,
          name: id,
          supportLevel: 'full',
          createdAt: now,
          nodeCount: 3,
        ),
      ));
    }
    models = ModelsController(artifacts, WorkerManager(null), quietLog());
    calls = [];
    written = [];
    deleted = 0;
    opened = 0;
    ProjectFolder.writer = (id, preferences) async => written.add(preferences);
  });

  tearDown(() {
    ProjectFolder.writer = null;
    root.deleteSync(recursive: true);
  });

  /// A host with one dataset and one folder mounted, one of them gone from disk.
  Future<Object?> host(String command, Map<String, Object?> args) async {
    calls.add(
      '$command ${args.entries.where((e) => e.key != 'projectId').map((e) => '${e.key}=${e.value}').join(' ')}'
          .trim(),
    );
    return switch (command) {
      'dataset_mounts' => [
        {'name': 'pets', 'path': '/data/pets', 'exists': true},
        {'name': 'cars', 'path': '/data/cars', 'exists': false},
      ],
      'directory_mounts' => [
        {'name': 'samples', 'path': '/data/samples', 'exists': true},
      ],
      _ => null,
    };
  }

  Future<void> pump(
    WidgetTester tester, {
    ProjectHostCall? call,
    Future<String?> Function()? pickFolder,
    ProjectSection initial = ProjectSection.general,
  }) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await models.load('p1');
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        ProjectEditor(
          project: project,
          models: models,
          canDelete: true,
          onDelete: () => deleted++,
          hostCall: call,
          pickFolder: pickFolder,
          onOpenEnvironment: () => opened++,
          onImportModel: () {},
          initial: initial,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> section(WidgetTester tester, ProjectSection s) async {
    await tester.tap(find.byKey(ValueKey('project-section-${s.name}')));
    await tester.pumpAndSettle();
  }

  testWidgets('has a tab for each part of the project, opening on General', (
    tester,
  ) async {
    await pump(tester);
    for (final s in ProjectSection.values) {
      expect(find.byKey(ValueKey('project-section-${s.name}')), findsOneWidget);
    }
    expect(find.text('Default model format'), findsOneWidget);
    expect(
      find.text('Dogs and cats'),
      findsOneWidget,
      reason: 'the description the project file holds',
    );
  });

  testWidgets('a choice is written into the project file through the host', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('format-safetensors')));
    await tester.pumpAndSettle();
    expect(written.last['defaultFormat'], 'safetensors');
    expect(written.last['description'], 'Dogs and cats');
    await section(tester, ProjectSection.python);
    await tester.tap(find.byKey(const ValueKey('python-3.12')));
    await tester.pumpAndSettle();
    expect(written.last['pythonVersion'], '3.12');
  });

  testWidgets('deleting the project asks first', (tester) async {
    await pump(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('delete-project')));
    await tester.tap(find.byKey(const ValueKey('delete-project')));
    await tester.pumpAndSettle();
    expect(deleted, 0);
    await tester.tap(find.byKey(const ValueKey('confirm-delete-project')));
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  testWidgets('the Python tab opens the Environment', (tester) async {
    await pump(tester, initial: ProjectSection.python);
    expect(find.text('Python version'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-environment')));
    expect(opened, 1);
  });

  testWidgets(
    'data lists what is mounted, says what is gone, and mounts and unmounts through the host',
    (tester) async {
      await pump(tester, call: host, pickFolder: () async => '/data/more');
      await section(tester, ProjectSection.data);
      expect(find.text('pets'), findsOneWidget);
      expect(find.text('cars'), findsOneWidget);
      expect(find.text('The folder is not there.'), findsOneWidget);
      expect(find.text('samples'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('remove-dataset-cars')));
      await tester.pumpAndSettle();
      expect(calls, contains('dataset_unmount name=cars'));
      await tester.tap(find.byKey(const ValueKey('add-folder')));
      await tester.pumpAndSettle();
      expect(calls, contains('directory_mount path=/data/more'));
      await tester.tap(find.byKey(const ValueKey('remove-folder-samples')));
      await tester.pumpAndSettle();
      expect(calls, contains('directory_unmount name=samples'));
    },
  );

  testWidgets('a refusal from the host is shown', (tester) async {
    Future<Object?> refusing(String command, Map<String, Object?> args) async {
      if (command == 'directory_mount') {
        throw AppError(
          ErrorCode.invalidRequest,
          'That name is taken.',
          component: 't',
        );
      }
      return host(command, args);
    }

    await pump(tester, call: refusing, pickFolder: () async => '/data/more');
    await section(tester, ProjectSection.data);
    await tester.tap(find.byKey(const ValueKey('add-folder')));
    await tester.pumpAndSettle();
    expect(find.text('That name is taken.'), findsOneWidget);
  });

  testWidgets(
    'artifacts are models and weights, each removable from the project',
    (tester) async {
      await pump(tester);
      await section(tester, ProjectSection.artifacts);
      expect(find.text('resnet.onnx'), findsOneWidget);
      expect(find.text('best.pt'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('remove-artifact-a2')));
      await tester.pumpAndSettle();
      expect(artifacts.items.map((i) => i.$1.id), ['a1']);
      expect(find.text('best.pt'), findsNothing);
      expect(find.text('No weights files yet.'), findsOneWidget);
    },
  );

  testWidgets('without a sandbox panel the tab says why', (tester) async {
    await pump(tester);
    await section(tester, ProjectSection.sandbox);
    expect(
      find.textContaining('Sandbox settings are part of notebooks'),
      findsOneWidget,
    );
  });
}
