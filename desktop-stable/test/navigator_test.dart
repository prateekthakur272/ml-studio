import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/inspector/help_topics.dart';
import 'package:ml_studio_desktop/features/inspector/inspector_tabs.dart';
import 'package:ml_studio_desktop/features/navigator/find_navigator.dart';
import 'package:ml_studio_desktop/features/navigator/jump_bar.dart';
import 'package:ml_studio_desktop/features/navigator/navigator_strip.dart';
import 'package:ml_studio_desktop/features/navigator/runs_navigator.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

class _Workflows implements WorkflowsBackend {
  _Workflows(this.defs, this.runList);
  final List<WorkflowDef> defs;
  final List<WorkflowRunInfo> runList;

  @override
  Future<WorkflowListing> list(String projectId) async =>
      WorkflowListing(defs, const []);
  @override
  Future<void> save(String projectId, WorkflowDef workflow) async {}
  @override
  Future<void> delete(String projectId, String name) async {}
  @override
  Future<WorkflowRunInfo> start(String projectId, String name) =>
      throw UnimplementedError();
  @override
  Future<void> cancel(String workflowRunId) async {}
  @override
  Future<List<WorkflowRunInfo>> runs(String projectId) async => runList;
  @override
  Stream<String> changes() => const Stream.empty();
}

void main() {
  late Directory root;
  late Project project;
  late ModelsController models;
  late WorkflowsController workflows;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mls-nav');
    final now = DateTime.utc(2026);
    project = Project(
      id: 'p1',
      name: 'Pets',
      rootPath: root.path,
      createdAt: now,
      updatedAt: now,
      schemaVersion: 1,
    );
    final artifacts = MemoryArtifacts();
    for (final (id, name, kind) in [
      ('a1', 'resnet.onnx', 'complete'),
      ('a2', 'best.pt', 'weights_only'),
    ]) {
      artifacts.items.add((
        Artifact(
          id: id,
          projectId: 'p1',
          displayName: name,
          uri: 'file://${root.path}/$name',
          format: kind == 'complete' ? 'onnx' : 'pytorch',
          artifactKind: kind,
          sizeBytes: 1,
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
          nodeCount: 1,
        ),
      ));
    }
    models = ModelsController(artifacts, WorkerManager(null), quietLog());
    await models.load('p1');
    Directory('${root.path}/notebooks').createSync();
    File('${root.path}/notebooks/Study.ipynb').writeAsStringSync(
      jsonEncode({
        'cells': [
          {
            'cell_type': 'code',
            'source': ['import torch\n', 'x = load_pets()\n'],
          },
        ],
      }),
    );
    File('${root.path}/notebooks/Broken.ipynb').writeAsStringSync('{');
    workflows = WorkflowsController(
      _Workflows(
        [
          WorkflowDef(
            name: 'nightly',
            steps: [
              WorkflowStep(
                id: 'fit',
                kind: 'train',
                config: {'dataset': 'pets', 'model': 'resnet18'},
              ),
            ],
          ),
        ],
        [
          WorkflowRunInfo(
            id: 'wr1',
            workflowName: 'nightly',
            status: 'completed',
            createdAt: DateTime.now().subtract(const Duration(hours: 2)),
            steps: const [WorkflowStepState(id: 'fit', status: 'completed')],
          ),
          WorkflowRunInfo(
            id: 'wr2',
            workflowName: 'nightly',
            status: 'failed',
            createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
            steps: const [WorkflowStepState(id: 'fit', status: 'failed')],
          ),
        ],
      ),
    );
    await workflows.load('p1');
  });

  tearDown(() {
    workflows.dispose();
    root.deleteSync(recursive: true);
  });

  ProjectSearch search({List<String>? opened}) => ProjectSearch(
    project: project,
    models: models,
    workflows: workflows,
    onOpenModel: (a) => opened?.add('model ${a.id}'),
    onOpenNotebook: (path) => opened?.add('notebook $path'),
    onOpenWorkflow: (name) => opened?.add('workflow $name'),
  );

  group('searching the project', () {
    test('finds items by name, split by what they are, and nothing for a blank query', () {
      final s = search();
      expect(s.search('  '), isEmpty);
      final hits = s.search('RES');
      expect(hits.map((h) => (h.group, h.title)).toSet(), {
        ('Models', 'resnet.onnx'),
        ('Workflows', 'nightly'), // its step trains resnet18
      });
      expect(s.search('best').single.group, 'Weights');
    });

    test('looks inside notebooks and workflows, and says what matched', () {
      final s = search();
      final inNotebook = s.search('load_pets').single;
      expect(inNotebook.group, 'Notebooks');
      expect(inNotebook.title, 'Study');
      expect(inNotebook.detail, 'x = load_pets()');
      final inWorkflow = s.search('resnet18').single;
      expect(inWorkflow.detail, 'step fit: model = resnet18');
      expect(s.search('fit').single.detail, 'step fit');
      expect(s.search('nothing like this'), isEmpty);
    });

    test('a hit opens what it found', () {
      final opened = <String>[];
      final s = search(opened: opened);
      s.search('resnet.onnx').single.open();
      s.search('Study').single.open();
      s.search('nightly').single.open();
      expect(opened, [
        'model a1',
        'notebook ${root.path}/notebooks/Study.ipynb',
        'workflow nightly',
      ]);
    });
  });

  group('the screens', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        withServices(FakeServices(), SizedBox(width: 320, child: child)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Find lists hits by group and opens the one that is clicked', (
      tester,
    ) async {
      final opened = <String>[];
      await pump(tester, FindNavigator(search: search(opened: opened)));
      expect(find.textContaining('Type to search'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('find-field')), 'study');
      await tester.pump();
      expect(find.text('NOTEBOOKS  1'), findsOneWidget);
      await tester.tap(find.text('Study'));
      expect(opened.single, startsWith('notebook '));
      await tester.enterText(find.byKey(const ValueKey('find-field')), 'zzz');
      await tester.pump();
      expect(find.textContaining('Nothing found for “zzz”'), findsOneWidget);
    });

    testWidgets('Runs lists every run newest first, whatever kind it is', (
      tester,
    ) async {
      final opened = <String>[];
      await pump(
        tester,
        RunsNavigator(
          project: project,
          workflows: workflows,
          onOpenWorkflow: opened.add,
        ),
      );
      final newest = tester
          .getTopLeft(find.byKey(const ValueKey('run-workflow-wr2')))
          .dy;
      final older = tester
          .getTopLeft(find.byKey(const ValueKey('run-workflow-wr1')))
          .dy;
      expect(newest, lessThan(older));
      expect(find.textContaining('5 min ago'), findsOneWidget);
      expect(find.textContaining('2 h ago'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('run-workflow-wr1')));
      expect(opened, ['nightly']);
    });

    testWidgets('Runs says so when nothing has run', (tester) async {
      await pump(tester, RunsNavigator(project: project));
      expect(find.textContaining('Nothing has been run'), findsOneWidget);
    });

    testWidgets(
      'the strip picks a navigator, counts issues and shows that something runs',
      (tester) async {
        var picked = NavigatorTab.project;
        await pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) => NavigatorStrip(
              current: picked,
              onSelect: (t) => setState(() => picked = t),
              issues: 3,
              issuesAreErrors: true,
              busy: true,
            ),
          ),
        );
        expect(find.text('3'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('navigator-runs-busy')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('navigator-find')));
        await tester.pump();
        expect(picked, NavigatorTab.find);
      },
    );

    testWidgets(
      'the jump bar shows the path, lists siblings at a step, and walks back and forward',
      (tester) async {
        var back = 0, forward = 0;
        final opened = <String>[];
        await pump(
          tester,
          JumpBar(
            segments: [
              const JumpSegment(label: 'Pets', icon: Icons.folder_rounded),
              JumpSegment(
                label: 'notebooks',
                icon: Icons.folder_rounded,
                siblings: [
                  JumpItem(
                    label: 'Study',
                    icon: Icons.article_outlined,
                    selected: true,
                    open: () => opened.add('Study'),
                  ),
                  JumpItem(
                    label: 'Other',
                    icon: Icons.article_outlined,
                    open: () => opened.add('Other'),
                  ),
                ],
              ),
              const JumpSegment(label: 'Study', icon: Icons.article_outlined),
            ],
            canGoBack: true,
            canGoForward: false,
            onBack: () => back++,
            onForward: () => forward++,
          ),
        );
        expect(find.text('Pets'), findsOneWidget);
        expect(find.text('notebooks'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('jump-back')));
        await tester.tap(find.byKey(const ValueKey('jump-forward')));
        expect(
          (back, forward),
          (1, 0),
          reason: 'there is nowhere forward to go',
        );
        await tester.tap(find.byKey(const ValueKey('jump-segment-1')));
        await tester.pumpAndSettle();
        expect(find.text('Study  ✓'), findsOneWidget);
        await tester.tap(find.text('Other'));
        await tester.pumpAndSettle();
        expect(opened, ['Other']);
      },
    );

    testWidgets(
      'a run list can be narrowed to what it is about, and says so when that is nothing',
      (tester) async {
        await pump(
          tester,
          RunsNavigator(
            project: project,
            workflows: workflows,
            about: 'NIGHTLY',
          ),
        );
        expect(find.byKey(const ValueKey('run-workflow-wr1')), findsOneWidget);
        await pump(
          tester,
          RunsNavigator(
            project: project,
            workflows: workflows,
            about: 'resnet',
            emptyNote: 'Nothing has been run on “resnet” yet.',
          ),
        );
        expect(find.byKey(const ValueKey('run-workflow-wr1')), findsNothing);
        expect(
          find.textContaining('Nothing has been run on “resnet”'),
          findsOneWidget,
        );
      },
    );

    testWidgets('the inspector strip picks Details, Help or History', (
      tester,
    ) async {
      var picked = InspectorTab.details;
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => InspectorStrip(
            current: picked,
            onSelect: (t) => setState(() => picked = t),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('inspector-help')));
      expect(picked, InspectorTab.help);
      await tester.tap(find.byKey(const ValueKey('inspector-history')));
      expect(picked, InspectorTab.history);
    });

    testWidgets('help says what the open editor is for', (tester) async {
      await pump(tester, HelpInspector(topic: helpFor(HelpKind.workflow)));
      expect(find.text('Workflow'), findsOneWidget);
      expect(find.textContaining('Save before running'), findsOneWidget);
    });

    test('every kind of editor has a topic with something to say', () {
      for (final kind in HelpKind.values) {
        final topic = helpFor(kind);
        expect(topic.title, isNotEmpty, reason: '$kind');
        expect(topic.summary, isNotEmpty, reason: '$kind');
        expect(topic.tips, isNotEmpty, reason: '$kind');
      }
    });
  });
}
