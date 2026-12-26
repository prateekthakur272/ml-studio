import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_backend.dart';
import 'package:ml_studio_desktop/features/datasets/dataset_view.dart';
import 'package:ml_studio_desktop/features/datasets/datasets_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

class _Backend implements DatasetBackend {
  String? options;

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
{"format": "yolo", "task": "detection", "fingerprint": "f1",
 "classes": [{"index": 0, "name": "cat", "count": 3, "splits": {"train": 3}}],
 "sample_count": 2, "box_count": 3, "unlabelled_count": 0,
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
    int limit = 60,
  }) async => const SamplePage(1, [
    SampleEntry(
      id: 0,
      name: 'row 1',
      split: 'train',
      hasImage: false,
      boxCount: 3,
    ),
  ]);

  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) async => SampleDetail.fromJson(const {'name': 'row 1'}, Uint8List(0));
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

void main() {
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
    expect(find.text('3 boxes'), findsOneWidget);

    await tester.tap(find.text('Statistics'));
    await tester.pumpAndSettle();
    expect(find.text('Boxes per class'), findsOneWidget);
    expect(find.text('Box size'), findsOneWidget);

    await tester.tap(find.text('Problems'));
    await tester.pumpAndSettle();
    expect(find.text('missing image'), findsOneWidget);

    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply split'));
    await tester.pumpAndSettle();
    expect(jsonDecode(repository.items.single.splitJson!)['train'], 0.8);
    expect(jsonDecode(backend.options!)['split']['seed'], 1);
  });
}
