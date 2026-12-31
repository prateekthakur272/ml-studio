import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/media/media_viewer.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart' show kTinyPng;
import 'support.dart';

class _Datasets implements DatasetRepository {
  final items = <Dataset>[];
  @override
  Future<void> save(Dataset dataset) async => items.add(dataset);
  @override
  Future<List<Dataset>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String datasetId) async {}
}

/// A dataset of three pictures.
class _Backend implements DatasetBackend {
  @override
  bool get ready => true;
  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async => DatasetDescription.fromJson({
    'format': 'folders',
    'task': 'classification',
    'fingerprint': 'f',
    'classes': [
      {
        'index': 0,
        'name': 'cat',
        'count': 3,
        'splits': {'train': 3},
      },
    ],
    'sample_count': 3,
    'splits': {'train': 3},
    'problems': <Object?>[],
    'problem_count': 0,
  });
  @override
  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 60,
  }) async => SamplePage(3, [
    for (var i = 0; i < 3; i++)
      SampleEntry(
        id: i,
        name: 'cat-$i.jpg',
        split: 'train',
        hasImage: true,
        boxCount: 0,
        label: 'cat',
      ),
  ]);
  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) async => SampleDetail.fromJson({
    'id': id,
    'name': 'cat-$id.jpg',
    'split': 'train',
    'has_image': true,
    'box_count': 0,
    'label': 'cat',
  }, kTinyPng);
}

Future<DatasetsController> boot(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final log = quietLog();
  final worker = WorkerManager(null);
  final projects = ProjectsController(MemoryProjects(), log);
  await projects.load();
  final models = ModelsController(MemoryArtifacts(), worker, log);
  final datasets = DatasetsController(
    _Datasets(),
    _Backend(),
    log,
    pickFolder: () async => null,
    pickFile: () async => null,
  );
  await tester.pumpWidget(
    MlStudioApp(
      projects: projects,
      tasks: TasksController(MemoryTasks(), worker, log),
      log: log,
      pickDirectory: () async => '/work',
      models: models,
      datasets: datasets,
      pickModelFile: () async => null,
      windowController: const DesktopWindowController(nativeChrome: false),
    ),
  );
  await projects.create('Demo', '/work');
  await tester.pumpAndSettle();
  await datasets.add(projects.projects.single, '/data/pets');
  await tester.pumpAndSettle();

  return datasets;
}

void main() {
  testWidgets(
    'a picture of a dataset opens in the viewer in a tab of its own',
    (tester) async {
      await boot(tester);

      // From the pane to the dataset, then to one of its pictures.
      await tester.tap(
        find
            .descendant(of: find.byType(Scaffold), matching: find.text('pets'))
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sample-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sample-1')));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }

      expect(find.byType(MediaViewer), findsOneWidget);
      // The picture that was clicked, alone: no gallery to step through.
      expect(find.text('cat-1.jpg'), findsWidgets);
      expect(find.byKey(const ValueKey('media-filmstrip')), findsNothing);
      expect(find.byKey(const ValueKey('media-next')), findsNothing);
      final tabs = find.byTooltip('Close tab').evaluate().length;

      // Another picture is another tab; the same one again is the tab it already has.
      Future<void> clickSample(int i) async {
        await tester.tap(
          find
              .descendant(
                of: find.byType(Scaffold),
                matching: find.text('pets'),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('sample-$i')));
        for (var k = 0; k < 6; k++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
      }

      await clickSample(2);
      expect(find.text('cat-2.jpg'), findsWidgets);
      expect(find.byType(MediaViewer), findsOneWidget);
      expect(find.byTooltip('Close tab'), findsNWidgets(tabs + 1));
      await clickSample(1);
      expect(find.text('cat-1.jpg'), findsWidgets);
      expect(find.byTooltip('Close tab'), findsNWidgets(tabs + 1));

      // Closing a tab closes its viewer.
      await closeTabOf(tester, lastTab());
      expect(find.byType(MediaViewer), findsOneWidget);
      await closeTabOf(tester, lastTab());
      expect(find.byType(MediaViewer), findsNothing);
    },
  );

  testWidgets(
    'how a dataset was left (size, annotations, filters) is kept across views, closing and reopening',
    (tester) async {
      final datasets = await boot(tester);
      Future<void> openFromPane() async {
        await tester.tap(
          find
              .descendant(
                of: find.byType(Scaffold),
                matching: find.text('pets'),
              )
              .first,
        );
        await tester.pumpAndSettle();
      }

      await openFromPane();
      await tester.tap(find.byKey(const ValueKey('thumb-large')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('split-train')));
      await tester.pumpAndSettle();
      final view = datasets.view(datasets.datasetsOf('p0')!.single.id)!;
      expect(view.thumb, 'large');

      // To another view and back.
      await tester.tap(find.byKey(const ValueKey('dataset-tab-statistics')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dataset-tab-samples')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-large')), findsOneWidget);
      expect(view.split, 'train');

      // Closing the tab and opening the dataset again.
      await closeTabOf(tester, lastTab());
      expect(datasets.view(view.dataset.id), isNull);
      await openFromPane();
      expect(find.byKey(const ValueKey('grid-large')), findsOneWidget);
      expect(datasets.view(view.dataset.id)!.split, 'train');
    },
  );

  testWidgets('the strip scrolls to the chosen tab when it is out of sight', (
    tester,
  ) async {
    await boot(tester);
    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();
    Future<void> openFromPane() async {
      await tester.tap(
        find
            .descendant(of: find.byType(Scaffold), matching: find.text('pets'))
            .first,
      );
      await tester.pumpAndSettle();
    }

    await openFromPane();
    for (final i in [0, 1, 2]) {
      await tester.tap(find.byKey(ValueKey('sample-$i')));
      for (var k = 0; k < 4; k++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      await openFromPane();
    }
    // The last picture opened is the chosen tab, and it can be seen.
    await tester.tap(find.byKey(const ValueKey('sample-2')));
    await tester.pumpAndSettle();
    final strip = tester.getRect(find.byKey(const ValueKey('tab-list')));
    final chosen = tester.getRect(lastTab());
    expect(chosen.right, lessThanOrEqualTo(strip.left + 1));
    expect(chosen.left, greaterThanOrEqualTo(0));
  });
}
