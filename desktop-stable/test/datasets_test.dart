import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_view.dart';
import 'package:ml_studio_desktop/features/playground/detection_view.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'fake_playground_backend.dart' show kTinyPng;

import 'package:ml_studio_desktop/features/media/media_models.dart';

import 'package:ml_studio_desktop/components/buttons.dart';

import 'support.dart';

class _Backend implements DatasetBackend {
  _Backend({this.hasImage = false, this.classification = false});

  /// A dataset of labelled pictures, with no boxes.
  final bool classification;

  /// Whether the samples have a picture (so a tile can be opened).
  final bool hasImage;
  String? options;
  String? lastSplit;
  int? lastClass;
  bool? lastProblemsOnly;

  @override
  bool get ready => true;

  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async {
    this.options = options;
    return DatasetDescription.fromJson(
      jsonDecode('''
{"format": "${classification ? 'folders' : 'yolo'}", "task": "${classification ? 'classification' : 'detection'}", "fingerprint": "f1",
 "classes": [{"index": 0, "name": "cat", "count": 3, "splits": {"train": 3}}],
 "sample_count": 2, "box_count": ${classification ? 0 : 3}, "unlabelled_count": 0,
 "splits": {"train": 2},
 "box_area": {"min": 0.1, "max": 0.5, "counts": [1, 2]},
 "problems": [{"kind": "missing image", "sample": null, "detail": "x.jpg"}],
 "problem_count": 1, "notes": []}''') as Map<String, dynamic>,
    );
  }

  @override
  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 50,
  }) async {
    lastSplit = split;
    lastClass = classIndex;
    lastProblemsOnly = problemsOnly;
    return SamplePage(1, [
      SampleEntry(
        id: 0,
        name: 'row 1',
        split: 'train',
        hasImage: hasImage,
        boxCount: 3,
      ),
    ]);
  }

  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) async => hasImage
      ? SampleDetail.fromJson(const {
          'id': 0,
          'name': 'row 1',
          'split': 'train',
          'has_image': true,
          'box_count': 0,
          'label': 'cat',
          'image_size': [1, 1],
          'boxes': [
            {
              'index': 0,
              'label': 'cat',
              'score': 1,
              'box': [0.1, 0.1, 0.6, 0.6],
            },
          ],
          'row': {'source': 'cats.csv'},
        }, kTinyPng)
      : SampleDetail.fromJson(const {'name': 'row 1'}, Uint8List(0));
}

class _Repository implements DatasetRepository {
  final items = <Dataset>[];

  @override
  Future<void> save(Dataset dataset) async {
    items.removeWhere((d) => d.id == dataset.id);
    items.add(dataset);
  }

  @override
  Future<List<Dataset>> list(String projectId) async => [...items];

  @override
  Future<void> remove(String projectId, String datasetId) async =>
      items.removeWhere((d) => d.id == datasetId);
}

/// Reading records the mount first, as the host asks, and then fails.
class _Unreadable extends _Backend {
  _Unreadable(this.repository);

  final _Repository repository;

  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async {
    await repository.save(
      Dataset(
        id: path,
        projectId: 'p',
        name: 'broken',
        path: path,
        format: 'unknown',
        task: 'unknown',
        sampleCount: 0,
        classCount: 0,
        fingerprint: '',
        createdAt: DateTime.utc(2026),
      ),
    );
    throw const FormatException('not a dataset');
  }
}

void main() {
  test('a dataset that cannot be read leaves nothing behind', () async {
    final repository = _Repository();
    final datasets = DatasetsController(
      repository,
      _Unreadable(repository),
      LogStore(),
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    await datasets.add(
      Project(
        id: 'p',
        name: 'P',
        rootPath: '/p',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      ),
      '/data/nothing',
    );
    expect(datasets.error, isNotNull);
    expect(repository.items, isEmpty);
  });

  testWidgets('a dataset is added, shown, charted and split', (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = _Backend();
    final repository = _Repository();
    final datasets = DatasetsController(
      repository,
      backend,
      LogStore(),
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    final project = Project(
      id: 'p',
      name: 'P',
      rootPath: '/p',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    await datasets.add(project, '/data/cats');
    final added = datasets.datasetsOf('p')!.single;
    expect((added.name, added.sampleCount, added.classCount), ('cats', 2, 1));

    await tester.pumpWidget(
      withServices(
        FakeServices(),
        DatasetView(controller: datasets.open(added)),
      ),
    );
    await tester.pumpAndSettle();
    // In the header's tile for the samples, and under the one sample (which has no picture, so it is not clickable).
    expect(find.text('3 boxes'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('dataset-tab-statistics')));
    await tester.pumpAndSettle();
    expect(find.text('Boxes per class'), findsOneWidget);
    expect(find.text('Box size'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dataset-tab-problems')));
    await tester.pumpAndSettle();
    expect(find.text('missing image'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dataset-tab-split')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply split'));
    await tester.pumpAndSettle();
    expect(jsonDecode(repository.items.single.splitJson!)['train'], 0.8);
    expect(jsonDecode(backend.options!)['split']['seed'], 1);
  });

  group('the dataset view', () {
    Future<(DatasetViewController, _Backend)> show(
      WidgetTester tester, {
      bool pictures = false,
      void Function(MediaPicture)? onOpenMedia,
    }) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = _Backend(hasImage: pictures);
      final datasets = DatasetsController(
        _Repository(),
        backend,
        LogStore(),
        pickFolder: () async => null,
        pickFile: () async => null,
      );
      final project = Project(
        id: 'p',
        name: 'P',
        rootPath: '/p',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      await datasets.add(project, '/data/cats');
      final controller = datasets.open(datasets.datasetsOf('p')!.single);
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          DatasetView(controller: controller, onOpenMedia: onOpenMedia),
        ),
      );
      await tester.pumpAndSettle();
      return (controller, backend);
    }

    testWidgets('the top says what the dataset is and where it is', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('cats'), findsWidgets);
      expect(find.text('YOLO'), findsOneWidget);
      expect(find.text('Object detection'), findsOneWidget);
      expect(find.text('/data/cats'), findsOneWidget);
      expect(find.byKey(const ValueKey('dataset-copy-path')), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('tile-samples')),
                matching: find.text('2'),
              ),
            )
            .data,
        '2',
      );
      expect(find.byKey(const ValueKey('tile-classes')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-splits')), findsOneWidget);
      expect(find.text('train 2 · 100%'), findsOneWidget);
      // No picture sizes were counted, so no size is made up.
      expect(find.byKey(const ValueKey('tile-size')), findsNothing);
    });

    testWidgets(
      'a problem is counted on its tile and on its tab, and the tile opens the list',
      (tester) async {
        final (c, _) = await show(tester);
        expect(find.byKey(const ValueKey('tile-problems')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tile-problems')));
        await tester.pumpAndSettle();
        expect(c.section, DatasetSection.problems);
        expect(find.text('missing image  1'), findsOneWidget);
        expect(find.text('x.jpg'), findsOneWidget);
      },
    );

    testWidgets('the filters list again with what was chosen', (tester) async {
      final (c, backend) = await show(tester);
      expect(find.byKey(const ValueKey('split-all')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('split-train')));
      await tester.pumpAndSettle();
      expect(backend.lastSplit, 'train');
      expect(c.split, 'train');
      await tester.tap(find.byKey(const ValueKey('problems-only')));
      await tester.pumpAndSettle();
      expect(backend.lastProblemsOnly, isTrue);
      await tester.tap(find.byKey(const ValueKey('problems-only')));
      await tester.pumpAndSettle();
      expect(backend.lastProblemsOnly, isFalse);
      await tester.tap(find.byKey(const ValueKey('split-all')));
      await tester.pumpAndSettle();
      expect(backend.lastSplit, '');
    });

    testWidgets(
      'the tiles are all as tall, and Read again is at the right edge',
      (tester) async {
        await show(tester);
        final heights = {
          for (final key in ['samples', 'classes', 'problems', 'splits'])
            key: tester.getSize(find.byKey(ValueKey('tile-$key'))).height,
        };
        expect(heights.values.toSet(), hasLength(1), reason: '$heights');
        final read = tester.getRect(find.widgetWithText(Btn, 'Read again'));
        expect(
          read.right,
          closeTo(1100 - 20, 0.5),
          reason: 'the padding of the header is all that is right of it',
        );
        final tops = {
          for (final key in ['samples', 'classes', 'problems', 'splits'])
            tester.getTopLeft(find.byKey(ValueKey('tile-$key'))).dy,
        };
        expect(tops, hasLength(1), reason: 'in one row');
      },
    );

    testWidgets(
      'the Annotated checkbox draws the boxes on the pictures, or not',
      (tester) async {
        MediaPicture? opened;
        final (c, _) = await show(
          tester,
          pictures: true,
          onOpenMedia: (s) => opened = s,
        );
        expect(find.byKey(const ValueKey('annotated')), findsOneWidget);
        expect(c.annotated, isFalse, reason: 'unchecked until asked for');
        expect(find.byType(DetectionView), findsNothing);
        await tester.tap(find.byKey(const ValueKey('annotated')));
        await tester.pumpAndSettle();
        expect(c.annotated, isTrue);
        expect(find.byType(DetectionView), findsOneWidget);
        // What the viewer opens with follows it.
        await tester.tap(find.byKey(const ValueKey('sample-0')));
        await tester.pump();
        expect(opened!.annotated, isTrue);
        await tester.tap(find.byKey(const ValueKey('annotated')));
        await tester.pumpAndSettle();
        expect(
          find.byType(DetectionView),
          findsNothing,
          reason: 'plain pictures',
        );
        expect(c.mediaPicture(0).annotated, isFalse);
      },
    );

    testWidgets('a dataset with no annotations has no such checkbox', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = _Backend(classification: true);
      final datasets = DatasetsController(
        _Repository(),
        backend,
        LogStore(),
        pickFolder: () async => null,
        pickFile: () async => null,
      );
      final project = Project(
        id: 'p',
        name: 'P',
        rootPath: '/p',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      await datasets.add(project, '/data/cats');
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          DatasetView(
            controller: datasets.open(datasets.datasetsOf('p')!.single),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('annotated')), findsNothing);
    });

    testWidgets('the size of the pictures can be changed', (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const ValueKey('thumb-large')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-large')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('thumb-small')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grid-small')), findsOneWidget);
    });

    testWidgets('a picture opens in a viewer of its own', (tester) async {
      MediaPicture? opened;
      await show(tester, pictures: true, onOpenMedia: (p) => opened = p);
      expect(
        find.text('3 boxes'),
        findsWidgets,
        reason: 'what the picture holds is on it',
      );
      await tester.tap(find.byKey(const ValueKey('sample-0')));
      await tester.pump();
      final picture = opened!;
      expect(picture.key, endsWith('#0'), reason: 'one viewer for each sample');
      expect(picture.title, 'row 1');
      expect(picture.subtitle, 'cats · train');
      final image = await picture.load();
      expect(image.bytes, kTinyPng);
      expect(image.label, 'cat');
      expect(image.info['source'], 'cats.csv');
      expect(image.info['Split'], 'train');
    });

    testWidgets('a sample that has no picture is not opened', (tester) async {
      MediaPicture? opened;
      await show(tester, onOpenMedia: (p) => opened = p);
      await tester.tap(find.byKey(const ValueKey('sample-0')));
      await tester.pump();
      expect(opened, isNull);
    });

    testWidgets('a problem that names a sample opens that sample alone', (
      tester,
    ) async {
      final backend = _Backend(hasImage: true);
      final datasets = DatasetsController(
        _Repository(),
        backend,
        LogStore(),
        pickFolder: () async => null,
        pickFile: () async => null,
      );
      final project = Project(
        id: 'p',
        name: 'P',
        rootPath: '/p',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        schemaVersion: 1,
      );
      await datasets.add(project, '/data/cats');
      final controller = datasets.open(datasets.datasetsOf('p')!.single);
      await controller.load();
      final picture = controller.mediaPicture(99);
      expect(picture.title, 'Sample 99');
      expect(picture.key, endsWith('#99'));
    });

    testWidgets('the split tab shows what a split would make', (tester) async {
      final (c, _) = await show(tester);
      c.show(DatasetSection.split);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-preview')), findsOneWidget);
      expect(
        find.textContaining('about 2 to train, 0 to validate and 0 to test'),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const ValueKey('split-Train %')), '50');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('split-preview')),
        findsNothing,
        reason: '50 + 10 + 10 is not 100',
      );
    });
  });

  testWidgets('the split bar has a height, so its colours are seen', (
    tester,
  ) async {
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        const Center(
          child: SizedBox(
            width: 400,
            child: SplitBar(splits: {'train': 8, 'val': 1, 'test': 1}),
          ),
        ),
      ),
    );
    final boxes = tester.widgetList<ColoredBox>(
      find.descendant(
        of: find.byType(SplitBar),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(boxes, hasLength(3));
    for (final box in boxes) {
      expect(
        tester.getSize(find.byWidget(box)).height,
        8,
        reason: 'a segment fills the bar',
      );
    }
  });

  group('helpers', () {
    test('numbers are written with thousands separators', () {
      expect(grouped(0), '0');
      expect(grouped(999), '999');
      expect(grouped(1000), '1,000');
      expect(grouped(1234567), '1,234,567');
    });

    test('the middle of a histogram is the middle sample\'s bin', () {
      expect(histogramMedian(const Histogram(0, 10, [0, 0, 0, 0, 0])), isNull);
      expect(histogramMedian(const Histogram(0, 10, [])), isNull);
      // Ten samples in the first bin of five: the middle is in it.
      expect(histogramMedian(const Histogram(0, 10, [10, 0, 0, 0, 0])), 1.0);
      expect(histogramMedian(const Histogram(0, 10, [1, 1, 1, 1, 6])), 9.0);
      expect(histogramMedian(const Histogram(0, 10, [3, 0, 3, 0, 3])), 5.0);
    });
  });
}
