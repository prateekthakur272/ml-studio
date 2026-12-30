import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_view.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_backend.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'support.dart';

/// A host that keeps workflows in memory.
class _Backend implements WorkflowsBackend {
  final saved = <String, WorkflowDef>{};
  final runList = <WorkflowRunInfo>[];
  final started = <String>[];
  final cancelled = <String>[];
  final deleted = <String>[];
  final events = StreamController<String>.broadcast();
  String? failSaveWith;
  List<String> problems = [];

  @override
  Future<WorkflowListing> list(String projectId) async =>
      WorkflowListing([for (final w in saved.values) w.copy()], problems);

  @override
  Future<void> save(String projectId, WorkflowDef workflow) async {
    if (failSaveWith != null) {
      throw AppError(ErrorCode.invalidRequest, failSaveWith!, component: 't');
    }
    saved[workflow.name] = workflow.copy();
  }

  @override
  Future<void> delete(String projectId, String name) async {
    deleted.add(name);
    saved.remove(name);
  }

  @override
  Future<WorkflowRunInfo> start(String projectId, String name) async {
    started.add(name);
    final run = WorkflowRunInfo(
      id: 'wr${runList.length}',
      workflowName: name,
      status: 'running',
      createdAt: DateTime.utc(2026),
      steps: const [WorkflowStepState(id: 'train', status: 'running')],
    );
    runList.insert(0, run);
    return run;
  }

  @override
  Future<void> cancel(String workflowRunId) async =>
      cancelled.add(workflowRunId);

  @override
  Future<List<WorkflowRunInfo>> runs(String projectId) async => [...runList];

  @override
  Stream<String> changes() => events.stream;
}

WorkflowDef flow({String dataset = 'pets'}) => WorkflowDef(
  name: 'flow',
  steps: [
    WorkflowStep(
      id: 'train',
      kind: 'train',
      config: {
        ...defaultsFor('train'),
        if (dataset.isNotEmpty) 'dataset': dataset,
      },
    ),
  ],
);

void main() {
  group('the workflow as the app holds it', () {
    test('steps wait only for steps that do not wait for them', () {
      final w = WorkflowDef(
        name: 'w',
        steps: [
          WorkflowStep(id: 'a', kind: 'train'),
          WorkflowStep(id: 'b', kind: 'evaluate', needs: ['a']),
          WorkflowStep(id: 'c', kind: 'evaluate', needs: ['b']),
        ],
      );
      expect(w.possibleNeeds('a'), isEmpty, reason: 'b and c wait for it');
      expect(w.possibleNeeds('b'), ['a']);
      expect(w.possibleNeeds('c'), ['a', 'b']);
      expect(w.freshId('train'), 'train');
      w.steps.add(WorkflowStep(id: 'train', kind: 'train'));
      expect(w.freshId('train'), 'train-2');
    });

    test(
      'renaming a step renames what points at it, in needs and in settings',
      () {
        final w = WorkflowDef(
          name: 'w',
          steps: [
            WorkflowStep(id: 'train', kind: 'train'),
            WorkflowStep(
              id: 'check',
              kind: 'evaluate',
              needs: ['train'],
              config: {
                'model': {'from': 'train'},
                'note': 'train',
              },
            ),
          ],
        );
        w.renameStep('train', 'fit');
        expect(w.steps[0].id, 'fit');
        expect(w.steps[1].needs, ['fit']);
        expect(w.steps[1].config['model'], {'from': 'fit'});
        expect(w.steps[1].config['note'], 'train', reason: 'only references');
      },
    );

    test('settings that say the same are the same, whatever order they were written in', () {
      final a = WorkflowDef.fromJson({
        'name': 'w',
        'steps': [
          {
            'id': 'a',
            'kind': 'train',
            'needs': [],
            'config': {'x': 1, 'y': 2},
          },
        ],
      });
      final b = WorkflowDef.fromJson({
        'steps': [
          {
            'config': {'y': 2, 'x': 1},
            'needs': [],
            'kind': 'train',
            'id': 'a',
          },
        ],
        'name': 'w',
      });
      expect(a.sameAs(b), isTrue);
      b.steps.first.config['x'] = 3;
      expect(a.sameAs(b), isFalse);
      expect(a.copy().sameAs(a), isTrue);
    });

    test('what is wrong is said before the host has to', () {
      expect(flow().problems(), isEmpty);
      expect(WorkflowDef(name: '', steps: []).problems(), hasLength(2));
      final twice = flow()..steps.add(WorkflowStep(id: 'train', kind: 'train'));
      expect(twice.problems().single, contains('Two steps are called "train"'));
      final badId = flow()..steps.first.id = 'Train!';
      expect(badId.problems().single, contains('the id is 1 to 40'));
    });

    test('a run is read from what the host sends', () {
      final run = WorkflowRunInfo.fromJson({
        'id': 'r1',
        'workflowName': 'flow',
        'status': 'failed',
        'createdAt': 1767225600000,
        'state': {
          'status': 'failed',
          'steps': [
            {
              'id': 'train',
              'status': 'completed',
              'runId': 'x',
              'output': '/m.onnx',
            },
            {'id': 'check', 'status': 'failed', 'error': 'No dataset.'},
            {'nonsense': true},
          ],
        },
      });
      expect(run.running, isFalse);
      expect(run.steps.map((s) => s.status), ['completed', 'failed']);
      expect(run.steps.first.output, '/m.onnx');
      expect(run.steps.last.error, 'No dataset.');
    });
  });

  group('the controller', () {
    late _Backend backend;
    late WorkflowsController c;
    setUp(() {
      backend = _Backend();
      c = WorkflowsController(backend);
    });
    tearDown(() async {
      c.dispose();
      await backend.events.close();
    });

    test(
      'lists what the host has, and says which files it could not read',
      () async {
        backend.saved['flow'] = flow();
        backend.problems = ['broken.json line 2: expected a value'];
        expect(c.isLoaded('p'), isFalse);
        await c.load('p');
        expect(c.workflowsOf('p').single.name, 'flow');
        expect(c.problemsOf('p').single, contains('broken.json'));
        expect(c.isLoaded('p'), isTrue);
      },
    );

    test('a new workflow starts with one training step to fill in', () async {
      expect(await c.create('p', 'fresh'), isNull);
      final made = backend.saved['fresh']!;
      expect(made.steps.single.kind, 'train');
      expect(made.steps.single.config['epochs'], 10);
      expect(c.workflow('p', 'fresh'), isNotNull);
    });

    test(
      'saving under another name replaces the old file, and a refusal is told',
      () async {
        backend.saved['flow'] = flow();
        await c.load('p');
        final renamed = flow()..name = 'better';
        expect(await c.save('p', renamed, replacing: 'flow'), isNull);
        expect(backend.saved.keys, ['better']);
        expect(backend.deleted, ['flow']);
        backend.failSaveWith = 'The name is taken.';
        expect(await c.save('p', flow()), 'The name is taken.');
      },
    );

    test(
      'a workflow that runs is followed as the host announces changes',
      () async {
        backend.saved['flow'] = flow();
        await c.load('p');
        expect(c.runsOf('p', 'flow'), isEmpty);
        expect(await c.start('p', 'flow'), isNull);
        expect(c.runsOf('p', 'flow').single.running, isTrue);
        backend.runList[0] = WorkflowRunInfo(
          id: 'wr0',
          workflowName: 'flow',
          status: 'completed',
          createdAt: DateTime.utc(2026),
          steps: const [WorkflowStepState(id: 'train', status: 'completed')],
        );
        backend.events.add('p');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.runsOf('p', 'flow').single.status, 'completed');
        await c.cancel('p', 'wr0');
        expect(backend.cancelled, ['wr0']);
      },
    );
  });

  group('the panel', () {
    late _Backend backend;
    late WorkflowsController controller;
    var renamedTo = '';
    var deleted = false;

    setUp(() async {
      backend = _Backend()..saved['flow'] = flow();
      controller = WorkflowsController(backend);
      await controller.load('p');
      renamedTo = '';
      deleted = false;
    });
    tearDown(() async {
      controller.dispose();
      await backend.events.close();
    });

    Future<void> pump(WidgetTester tester, {PresetsController? presets}) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          WorkflowView(
            controller: controller,
            presets: presets,
            projectId: 'p',
            name: 'flow',
            datasetNames: const ['pets', 'cars'],
            modelChoices: const [
              ('resnet.onnx', '/p/artifacts/models/resnet.onnx'),
            ],
            onRenamed: (n) => renamedTo = n,
            onDeleted: () => deleted = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder text(String key) => find.byKey(ValueKey(key));

    testWidgets('shows its steps as fields and saves what was changed', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Training'), findsOneWidget);
      expect(
        tester
                .widget<Btn>(find.byKey(const ValueKey('workflow-save')))
                .onClick !=
            null,
        isFalse,
      );
      await tester.enterText(
        find.descendant(
          of: text('train/epochs'),
          matching: find.byType(TextField),
        ),
        '5',
      );
      await tester.pump();
      expect(
        tester
                .widget<Btn>(find.byKey(const ValueKey('workflow-save')))
                .onClick !=
            null,
        isTrue,
      );
      expect(find.textContaining('Save before running'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('workflow-save')));
      await tester.pumpAndSettle();
      expect(backend.saved['flow']!.steps.single.config['epochs'], 5);
      expect(backend.saved['flow']!.steps.single.config['dataset'], 'pets');
      expect(find.textContaining('Save before running'), findsNothing);
    });

    testWidgets('a half-typed number is told, not saved', (tester) async {
      await pump(tester);
      await tester.enterText(
        find.descendant(
          of: text('train/epochs'),
          matching: find.byType(TextField),
        ),
        '5x',
      );
      await tester.pump();
      expect(
        find.textContaining('Epochs must be a whole number'),
        findsOneWidget,
      );
      expect(
        tester
                .widget<Btn>(find.byKey(const ValueKey('workflow-save')))
                .onClick !=
            null,
        isFalse,
      );
      await tester.enterText(
        find.descendant(
          of: text('train/epochs'),
          matching: find.byType(TextField),
        ),
        '7',
      );
      await tester.pump();
      expect(find.textContaining('Epochs must be'), findsNothing);
    });

    testWidgets('it runs only what is saved and has a dataset to work on', (
      tester,
    ) async {
      await pump(tester);
      expect(
        tester
                .widget<Btn>(find.byKey(const ValueKey('workflow-run')))
                .onClick !=
            null,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('add-evaluate-step')));
      await tester.pump();
      // The new evaluation has no dataset or model yet: told, and not runnable.
      expect(
        find.textContaining('Step "evaluate": choose a dataset.'),
        findsOneWidget,
      );
      expect(
        tester
                .widget<Btn>(find.byKey(const ValueKey('workflow-run')))
                .onClick !=
            null,
        isFalse,
      );
    });

    testWidgets(
      'an evaluation can score the model a training step makes, and then waits for it',
      (tester) async {
        await pump(tester);
        await tester.tap(find.byKey(const ValueKey('add-evaluate-step')));
        await tester.pump();
        await tester.tap(text('evaluate/model'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('The model made by step "train"').last);
        await tester.pumpAndSettle();
        await tester.tap(text('evaluate/dataset'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('pets').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('workflow-save')));
        await tester.pumpAndSettle();
        final eval = backend.saved['flow']!.steps.last;
        expect(eval.config['model'], {'from': 'train'});
        expect(eval.needs, ['train']);
        expect(eval.config['dataset'], 'pets');
        expect(eval.config['confidence'], 0.25);
      },
    );

    testWidgets('renaming a step keeps what points at it pointing', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('add-evaluate-step')));
      await tester.pump();
      await tester.tap(text('evaluate/model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The model made by step "train"').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: text('train/id'), matching: find.byType(TextField)),
        'fit',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('workflow-save')));
      await tester.pumpAndSettle();
      final steps = backend.saved['flow']!.steps;
      expect(steps.first.id, 'fit');
      expect(steps.last.needs, ['fit']);
      expect(steps.last.config['model'], {'from': 'fit'});
    });

    testWidgets('removing a step takes it out of what waits for it', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('add-evaluate-step')));
      await tester.pump();
      await tester.tap(text('evaluate/model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The model made by step "train"').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('train/remove')));
      await tester.pump();
      expect(find.text('Training'), findsNothing);
      expect(find.text('Evaluation'), findsOneWidget);
    });

    testWidgets(
      'a running workflow shows how each step goes and can be cancelled',
      (tester) async {
        backend.runList.add(
          WorkflowRunInfo(
            id: 'wr9',
            workflowName: 'flow',
            status: 'running',
            createdAt: DateTime.utc(2026),
            steps: const [
              WorkflowStepState(id: 'train', status: 'running'),
              WorkflowStepState(id: 'check', status: 'pending'),
            ],
          ),
        );
        await controller.refreshRuns('p');
        await pump(tester);
        expect(find.byKey(const ValueKey('workflow-run-wr9')), findsOneWidget);
        expect(find.text('Running'), findsWidgets);
        expect(find.byKey(const ValueKey('workflow-run')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('workflow-cancel')));
        await tester.pumpAndSettle();
        expect(backend.cancelled, ['wr9']);
      },
    );

    testWidgets('earlier runs are behind a link, and a failure says why', (
      tester,
    ) async {
      for (final (i, status) in [(2, 'failed'), (1, 'completed')]) {
        backend.runList.add(
          WorkflowRunInfo(
            id: 'r$i',
            workflowName: 'flow',
            status: status,
            createdAt: DateTime.utc(2026, 1, i),
            steps: [
              WorkflowStepState(
                id: 'train',
                status: status,
                error: status == 'failed' ? 'No dataset.' : null,
              ),
            ],
          ),
        );
      }
      await controller.refreshRuns('p');
      await pump(tester);
      expect(find.textContaining('No dataset.'), findsOneWidget);
      expect(find.byKey(const ValueKey('workflow-run-r1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('workflow-earlier')));
      await tester.pump();
      expect(find.byKey(const ValueKey('workflow-run-r1')), findsOneWidget);
    });

    testWidgets('a new name saves the workflow under it', (tester) async {
      await pump(tester);
      await tester.enterText(
        find.descendant(
          of: text('workflow-name'),
          matching: find.byType(TextField),
        ),
        'better',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('workflow-save')));
      await tester.pumpAndSettle();
      expect(backend.saved.keys, ['better']);
      expect(renamedTo, 'better');
    });

    testWidgets('what the host refuses is shown beside the buttons', (
      tester,
    ) async {
      backend.failSaveWith = 'Step "train" needs itself.';
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('add-train-step')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('workflow-save')));
      await tester.pumpAndSettle();
      expect(find.text('Step "train" needs itself.'), findsOneWidget);
    });

    testWidgets('deleting asks first', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('workflow-delete')));
      await tester.pumpAndSettle();
      expect(backend.deleted, isEmpty);
      await tester.tap(find.byKey(const ValueKey('workflow-delete-confirm')));
      await tester.pumpAndSettle();
      expect(backend.deleted, ['flow']);
      expect(deleted, isTrue);
    });

    group('with presets', () {
      late _PresetStore store;
      late PresetsController presets;

      setUp(() async {
        store = _PresetStore()
          ..items = [
            Preset(
              kind: 'train',
              name: 'quick',
              config: {'model': 'simple_cnn', 'epochs': 2, 'dataset': 'cars'},
            ),
            Preset(
              kind: 'evaluate',
              name: 'strict',
              config: {
                'confidence': 0.9,
                'model': '/p/artifacts/models/resnet.onnx',
              },
            ),
          ];
        presets = PresetsController(store);
        await presets.load('p');
      });

      testWidgets(
        'a training step is filled from a preset and saved with what it said',
        (tester) async {
          await pump(tester, presets: presets);
          await tester.tap(find.byKey(const ValueKey('preset-pick-train')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('quick').last);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('workflow-save')));
          await tester.pumpAndSettle();
          final step = backend.saved['flow']!.steps.single;
          expect(step.config['model'], 'simple_cnn');
          expect(step.config['epochs'], 2);
          expect(step.config['dataset'], 'cars');
          expect(
            step.config['batch_size'],
            32,
            reason: 'what the preset does not say stays',
          );
        },
      );

      testWidgets('only presets of the step’s own kind are offered', (
        tester,
      ) async {
        await pump(tester, presets: presets);
        await tester.tap(find.byKey(const ValueKey('preset-pick-train')));
        await tester.pumpAndSettle();
        expect(find.text('quick'), findsWidgets);
        expect(find.text('strict'), findsNothing);
      });

      testWidgets(
        'an evaluation that scores another step keeps doing so when the preset has no model',
        (tester) async {
          backend.saved['flow']!.steps.add(
            WorkflowStep(
              id: 'check',
              kind: 'evaluate',
              needs: ['train'],
              config: {
                'dataset': 'pets',
                'model': {'from': 'train'},
              },
            ),
          );
          store.items = [
            Preset(
              kind: 'evaluate',
              name: 'loose',
              config: {'confidence': 0.6},
            ),
          ];
          await presets.load('p');
          await controller.load('p');
          await pump(tester, presets: presets);
          await tester.tap(find.byKey(const ValueKey('preset-pick-check')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('loose').last);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('workflow-save')));
          await tester.pumpAndSettle();
          final check = backend.saved['flow']!.steps.last;
          expect(check.config['confidence'], 0.6);
          expect(check.config['model'], {'from': 'train'});
        },
      );

      testWidgets('a step is saved as a preset with its settings', (
        tester,
      ) async {
        await pump(tester, presets: presets);
        await tester.tap(find.byKey(const ValueKey('preset-save-as-train')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText).last, 'from the flow');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('rename-confirm')));
        await tester.pumpAndSettle();
        final saved = store.items.firstWhere((p) => p.name == 'from the flow');
        expect(saved.kind, 'train');
        expect(saved.config['dataset'], 'pets');
        expect(saved.config['epochs'], 10);
      });

      testWidgets(
        'a step that scores another step’s model cannot be a preset, and says why',
        (tester) async {
          backend.saved['flow']!.steps.add(
            WorkflowStep(
              id: 'check',
              kind: 'evaluate',
              needs: ['train'],
              config: {
                'dataset': 'pets',
                'model': {'from': 'train'},
              },
            ),
          );
          await controller.load('p');
          await pump(tester, presets: presets);
          final before = store.items.length;
          await tester.tap(find.byKey(const ValueKey('preset-save-as-check')));
          await tester.pumpAndSettle();
          expect(find.textContaining('a preset cannot hold'), findsOneWidget);
          expect(find.byKey(const ValueKey('rename-confirm')), findsNothing);
          expect(store.items.length, before);
        },
      );

      testWidgets('without a presets controller there is no preset line', (
        tester,
      ) async {
        await pump(tester);
        expect(find.byKey(const ValueKey('preset-pick-train')), findsNothing);
      });
    });
  });
}

class _PresetStore implements PresetsBackend {
  List<Preset> items = [];

  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async =>
      (presets: [for (final p in items) p.copy()], problems: const <String>[]);
  @override
  Future<void> save(String projectId, Preset preset) async {
    items = [
      for (final p in items)
        if (!(p.kind == preset.kind && p.name == preset.name)) p,
      preset.copy(),
    ];
  }

  @override
  Future<void> delete(String projectId, String kind, String name) async {
    items = [
      for (final p in items)
        if (!(p.kind == kind && p.name == name)) p,
    ];
  }
}
