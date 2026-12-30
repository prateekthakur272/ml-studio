import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/components/inspector.dart';
import 'package:ml_studio_desktop/features/inspector/item_details.dart';
import 'package:ml_studio_desktop/features/packages/packages_controller.dart';
import 'package:ml_studio_desktop/features/packages/package_models.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflow_models.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

Map<String, String> flat(ItemDetails d) => {
  for (final s in d.sections)
    for (final e in s.entries) '${s.id}/${e.label}': e.value,
};

void main() {
  const pal = darkPal;

  test('a workflow says what it is made of and how its last run went', () {
    final w = WorkflowDef(
      name: 'nightly',
      steps: [
        WorkflowStep(id: 'fit', kind: 'train'),
        WorkflowStep(id: 'score', kind: 'evaluate', needs: ['fit']),
      ],
    );
    final runs = [
      WorkflowRunInfo(
        id: 'r2',
        workflowName: 'nightly',
        status: 'failed',
        createdAt: DateTime.utc(2026, 1, 2),
        steps: const [
          WorkflowStepState(id: 'fit', status: 'completed'),
          WorkflowStepState(id: 'score', status: 'failed'),
        ],
      ),
      WorkflowRunInfo(
        id: 'r1',
        workflowName: 'nightly',
        status: 'completed',
        createdAt: DateTime.utc(2026),
        steps: const [],
      ),
    ];
    final d = workflowDetails(pal, w, runs, projectRoot: '/p');
    expect(d.badge, 'Workflow');
    final facts = flat(d);
    expect(facts['workflow/Steps'], '2 steps · 1 training · 1 evaluation');
    expect(facts['workflow/File'], '/p/workflows/nightly.json');
    expect(facts['steps/score'], 'evaluate · after fit');
    expect(facts['steps/fit'], 'train');
    expect(facts['runs/Last run'], 'failed');
    expect(facts['runs/Steps done'], '1 of 2');
    expect(facts['runs/Runs so far'], '2');
  });

  test('a workflow never run says so', () {
    final d = workflowDetails(
      pal,
      WorkflowDef(
        name: 'w',
        steps: [WorkflowStep(id: 'a', kind: 'train')],
      ),
      const [],
      projectRoot: '/p',
    );
    expect(flat(d)['runs/Last run'], 'never');
    expect(flat(d)['workflow/Steps'], '1 step · 1 training');
  });

  test(
    'a preset lists its settings one to a line, nested ones with their parent',
    () {
      final preset = Preset(
        kind: 'train',
        name: 'quick',
        description: 'Two epochs',
        config: {
          'epochs': 2,
          'augment': {'flip': true, 'color': false},
        },
      );
      final facts = flat(presetDetails(preset, projectRoot: '/p'));
      expect(facts['preset/For'], 'Training');
      expect(facts['preset/About'], 'Two epochs');
      expect(facts['preset/File'], '/p/workflows/presets/train/quick.json');
      expect(facts['settings/epochs'], '2');
      expect(facts['settings/augment.flip'], 'true');
      expect(facts['settings/augment.color'], 'false');
      expect(
        flat(
          presetDetails(
            Preset(kind: 'train', name: 'x'),
            projectRoot: '/p',
          ),
        ).containsKey('preset/About'),
        isFalse,
      );
    },
  );

  test('the environment says whether it exists, and what was added', () {
    final none = ProjectPackages();
    expect(
      flat(environmentDetails(pal, none))['environment/Status'],
      'reading…',
    );
    none.loaded = true;
    expect(
      flat(environmentDetails(pal, none))['environment/Status'],
      'not made yet',
    );
    final ready = ProjectPackages()
      ..loaded = true
      ..ready = true
      ..python = '/p/.venv/bin/python'
      ..pythonVersion = '3.12.9'
      ..busy = 'Adding pandas'
      ..packages = [
        const InstalledPackage('torch', '2.5', direct: true),
        const InstalledPackage('numpy', '2.1', direct: false),
      ];
    final facts = flat(environmentDetails(pal, ready));
    expect(facts['environment/Status'], 'ready');
    expect(facts['environment/Python'], '3.12.9');
    expect(facts['environment/Packages'], '2');
    expect(facts['environment/Now'], 'Adding pandas');
    expect(facts['added/torch'], '2.5');
    expect(facts.containsKey('added/numpy'), isFalse);
  });

  test('a training run says how it went and what it used', () {
    final run = TrainingRun(
      id: 't',
      projectId: 'p',
      name: 'pets',
      architecture: 'resnet18',
      datasetId: 'd',
      datasetName: 'pets-data',
      status: 'completed',
      runDir: '/p/runs/t',
      configJson: jsonEncode({
        'name': 'pets',
        'epochs': 8,
        'lr': 0.001,
        'augment': {'flip': true},
      }),
      epochs: 8,
      bestEpoch: 7,
      bestValAcc: 0.884,
      modelName: 'pets.onnx',
      createdAt: DateTime.utc(2026),
    );
    final d = trainingDetails(pal, run);
    final facts = flat(d);
    expect(d.badge, 'Training');
    expect(facts['training/Best accuracy'], '88.4% (epoch 7)');
    expect(facts['training/Made'], 'pets.onnx');
    expect(facts['settings/lr'], '0.001');
    expect(facts.containsKey('settings/name'), isFalse);
    expect(
      facts.containsKey('settings/augment'),
      isFalse,
      reason: 'only plain settings',
    );
    // A run whose settings cannot be read still has its facts.
    final broken = TrainingRun(
      id: 't2',
      projectId: 'p',
      name: 'x',
      architecture: 'a',
      datasetId: 'd',
      datasetName: 'n',
      status: 'failed',
      runDir: '/r',
      configJson: '{',
      epochs: 1,
      error: 'No dataset.',
      createdAt: DateTime.utc(2026),
    );
    expect(flat(trainingDetails(pal, broken))['training/Error'], 'No dataset.');
  });

  test(
    'a notebook is counted, and one that cannot be read still has a name',
    () {
      final dir = Directory.systemTemp.createTempSync('mls-nbd');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/Study.ipynb').writeAsStringSync(
        jsonEncode({
          'cells': [
            {'cell_type': 'code', 'source': 'x = 1'},
            {'cell_type': 'markdown', 'source': '# hi'},
          ],
          'metadata': {
            'kernelspec': {'language': 'python', 'name': 'python3'},
          },
        }),
      );
      File('${dir.path}/Bad.ipynb').writeAsStringSync('{');
      final good = flat(notebookDetails('${dir.path}/Study.ipynb'));
      expect(good['notebook/Name'], 'Study');
      expect(good['notebook/Cells'], '2 (1 code)');
      expect(good['notebook/Language'], 'python');
      final bad = flat(notebookDetails('${dir.path}/Bad.ipynb'));
      expect(bad['notebook/Name'], 'Bad');
      expect(bad['notebook/Cells'], '0 (0 code)');
      expect(InspectorEntry, isNotNull);
    },
  );
}
