// Renders the dataset view and the picture viewer with made-up pictures, to look at.
//
//   ML_STUDIO_BUNDLE=0 flutter test integration_test/media_shots_test.dart -d macos \
//     --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_view.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_desktop/features/media/image_analysis.dart'
    show ViewChannel;
import 'package:ml_studio_desktop/features/media/media_models.dart';
import 'package:ml_studio_desktop/features/media/media_viewer.dart';
import 'package:ml_studio_desktop/features/media/media_viewer_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../test/support.dart';

const _dir = String.fromEnvironment('SCREENSHOT_DIR');
const _dark = bool.fromEnvironment('DARK');

/// A made-up picture: a sky, a ground and a few coloured shapes that differ by [seed].
Future<Uint8List> picture(int seed, {int w = 640, int h = 480}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h * 0.6),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h * 0.6), [
        HSLColor.fromAHSL(1, (seed * 47) % 360, 0.6, 0.65).toColor(),
        const Color(0xFFF2F6FA),
      ]),
  );
  canvas.drawRect(
    Rect.fromLTWH(0, h * 0.6, w.toDouble(), h * 0.4),
    Paint()
      ..color = HSLColor.fromAHSL(
        1,
        (seed * 47 + 120) % 360,
        0.4,
        0.35,
      ).toColor(),
  );
  for (var i = 0; i < 3; i++) {
    canvas.drawCircle(
      Offset(w * (0.2 + 0.3 * i) + seed * 7 % 40, h * (0.45 + 0.1 * (i % 2))),
      28 + 14.0 * ((seed + i) % 3),
      Paint()
        ..color = HSLColor.fromAHSL(
          1,
          (seed * 83 + i * 90) % 360,
          0.8,
          0.5,
        ).toColor(),
    );
  }
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

class _Backend implements DatasetBackend {
  _Backend(this.pictures);
  final List<Uint8List> pictures;
  @override
  bool get ready => true;
  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async => DatasetDescription.fromJson({
    'format': 'yolo',
    'task': 'detection',
    'fingerprint': 'f',
    'classes': [
      {
        'index': 0,
        'name': 'cat',
        'count': 480,
        'splits': {'train': 380, 'val': 60, 'test': 40},
      },
      {
        'index': 1,
        'name': 'dog',
        'count': 310,
        'splits': {'train': 250, 'val': 40, 'test': 20},
      },
      {
        'index': 2,
        'name': 'bird',
        'count': 70,
        'splits': {'train': 55, 'val': 10, 'test': 5},
      },
    ],
    'sample_count': 3680,
    'box_count': 860,
    'unlabelled_count': 12,
    'splits': {'train': 2944, 'val': 368, 'test': 368},
    'image_width': {
      'min': 320,
      'max': 1920,
      'counts': [30, 120, 900, 1500, 800, 250, 60, 20],
    },
    'image_height': {
      'min': 240,
      'max': 1080,
      'counts': [40, 160, 1100, 1400, 700, 200, 60, 20],
    },
    'boxes_per_image': {
      'min': 0,
      'max': 8,
      'counts': [12, 2100, 900, 400, 160, 60, 30, 10],
    },
    'box_area': {
      'min': 0.01,
      'max': 0.8,
      'counts': [400, 300, 90, 40, 20, 6, 3, 1],
    },
    'problems': [
      {'kind': 'missing label', 'sample': 3, 'detail': 'cat-0031.txt'},
      {
        'kind': 'box outside image',
        'sample': 5,
        'detail': 'dog-0102.jpg: a box ends past the edge',
      },
      {'kind': 'unreadable image', 'sample': null, 'detail': 'bird-0007.jpg'},
    ],
    'problem_count': 3,
    'notes': <Object?>[],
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
  }) async => SamplePage(3680, [
    for (var i = 0; i < 18; i++)
      SampleEntry(
        id: i,
        name:
            '${['cat', 'dog', 'bird'][i % 3]}-${(i * 7).toString().padLeft(4, '0')}.jpg',
        split: ['train', 'train', 'val', 'test'][i % 4],
        hasImage: true,
        boxCount: 1 + i % 3,
        label: ['cat', 'dog', 'bird'][i % 3],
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
    'name':
        '${['cat', 'dog', 'bird'][id % 3]}-${(id * 7).toString().padLeft(4, '0')}.jpg',
    'split': ['train', 'train', 'val', 'test'][id % 4],
    'has_image': true,
    'box_count': 2,
    'label': ['cat', 'dog', 'bird'][id % 3],
    'image_size': [640, 480],
    'boxes': [
      {
        'index': id % 3,
        'label': ['cat', 'dog', 'bird'][id % 3],
        'score': 1,
        'box': [0.12, 0.3, 0.42, 0.78],
      },
      {
        'index': (id + 1) % 3,
        'label': ['cat', 'dog', 'bird'][(id + 1) % 3],
        'score': 1,
        'box': [0.55, 0.25, 0.85, 0.7],
      },
    ],
    'row': {'source': 'train/images', 'camera': 'IMG_4412'},
  }, pictures[id % pictures.length]);
}

class _Repo implements DatasetRepository {
  final items = <Dataset>[];
  @override
  Future<void> save(Dataset dataset) async => items.add(dataset);
  @override
  Future<List<Dataset>> list(String projectId) async => [...items];
  @override
  Future<void> remove(String projectId, String datasetId) async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('dataset view and viewer', (tester) async {
    expect(_dir, isNotEmpty, reason: 'pass --dart-define=SCREENSHOT_DIR=…');
    Directory(_dir).createSync(recursive: true);
    final pictures = (await tester.runAsync(
      () async => [for (var i = 0; i < 6; i++) await picture(i)],
    ))!;
    final boundary = GlobalKey();
    final datasets = DatasetsController(
      _Repo(),
      _Backend(pictures),
      LogStore(),
      pickFolder: () async => null,
      pickFile: () async => null,
    );
    final project = Project(
      id: 'p',
      name: 'Pets',
      rootPath: '/p',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      schemaVersion: 1,
    );
    await datasets.add(project, '/data/pets-detection');
    final controller = datasets.open(datasets.datasetsOf('p')!.single);
    final shown = ValueNotifier<Widget?>(null);
    final services = FakeServices();
    final pal = MlStudioTheme.palFor(_dark);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: PalScope(
          pal: pal,
          child: Theme(
            data: MlStudioTheme.makeTheme(_dark),
            child: AppServicesScope(
              services: services.services,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: MlStudioTheme.makeTheme(_dark),
                home: Scaffold(
                  body: ValueListenableBuilder<Widget?>(
                    valueListenable: shown,
                    builder: (context, w, _) => w ?? const SizedBox(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> wait([int ms = 600]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
    }

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 300));
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }

    MediaPicture? opened;
    shown.value = DatasetView(
      controller: controller,
      onOpenMedia: (s) => opened = s,
    );
    await wait(1500);
    await shot('m1-dataset-samples');
    controller.show(DatasetSection.statistics);
    await wait();
    await shot('m2-dataset-statistics');
    controller.show(DatasetSection.problems);
    await wait();
    await shot('m3-dataset-problems');
    controller.show(DatasetSection.split);
    await wait();
    await shot('m4-dataset-split');

    controller.show(DatasetSection.samples);
    await wait();
    final viewer = MediaViewerController(controller.mediaPicture(4));
    shown.value = MediaViewer(controller: viewer);
    await wait(1500);
    viewer.actualSize();
    await wait();
    await shot('m5-viewer');
    viewer.setChannel(ViewChannel.red);
    viewer.setBrightness(0.1);
    viewer.setContrast(1.4);
    viewer.fit();
    await wait();
    await shot('m6-viewer-red-channel');
    viewer.resetAdjustments();
    final second = MediaViewerController(controller.mediaPicture(5));
    await wait(1200);
    await viewer.compareWith(second.source.title, second.picture!.media);
    viewer.setSplit(0.5);
    await wait(1200);
    await shot('m7-viewer-compare');
    expect(opened, isNull);
    viewer.dispose();
    second.dispose();
  });
}
