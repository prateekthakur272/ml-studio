import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart' show Color;
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../components/inspector.dart';
import '../../theme/theme.dart';
import '../packages/packages_controller.dart';
import '../presets/presets_controller.dart';
import '../workflows/workflow_models.dart';

/// The facts about what an editor has open, for the Details inspector: a badge naming the kind of thing and the sections
/// of properties. Plain data in, plain data out, so each can be tested without a window.
class ItemDetails {
  const ItemDetails(this.badge, this.sections);

  final String badge;
  final List<InspectorSectionData> sections;
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

String _when(DateTime t) => '${t.toLocal()}'.split('.').first;

/// A workflow: what it is made of, and how its last run went.
ItemDetails workflowDetails(
  Pal pal,
  WorkflowDef workflow,
  List<WorkflowRunInfo> runs, {
  required String projectRoot,
}) {
  final trains = workflow.steps.where((s) => s.kind == 'train').length;
  final evaluations = workflow.steps.length - trains;
  final latest = runs.isEmpty ? null : runs.first;
  Color? colourOf(String status) => switch (status) {
    'completed' => pal.ok,
    'failed' => pal.err,
    'running' => pal.accent,
    _ => null,
  };
  return ItemDetails('Workflow', [
    InspectorSectionData(
      id: 'workflow',
      title: 'WORKFLOW',
      entries: [
        InspectorEntry(label: 'Name', value: workflow.name, mono: false),
        InspectorEntry(
          label: 'Steps',
          value: [
            _plural(workflow.steps.length, 'step', 'steps'),
            if (trains > 0) _plural(trains, 'training', 'trainings'),
            if (evaluations > 0)
              _plural(evaluations, 'evaluation', 'evaluations'),
          ].join(' · '),
          mono: false,
        ),
        InspectorEntry(
          label: 'File',
          value: p.join(projectRoot, 'workflows', '${workflow.name}.json'),
        ),
      ],
    ),
    InspectorSectionData(
      id: 'steps',
      title: 'STEPS',
      badgeCount: workflow.steps.length,
      entries: [
        for (final s in workflow.steps)
          InspectorEntry(
            label: s.id,
            value: s.needs.isEmpty
                ? s.kind
                : '${s.kind} · after ${s.needs.join(', ')}',
            mono: false,
          ),
      ],
    ),
    InspectorSectionData(
      id: 'runs',
      title: 'RUNS',
      badgeCount: runs.length,
      entries: latest == null
          ? const [
              InspectorEntry(label: 'Last run', value: 'never', mono: false),
            ]
          : [
              InspectorEntry(
                label: 'Last run',
                value: latest.status,
                mono: false,
                valueColor: colourOf(latest.status),
              ),
              InspectorEntry(label: 'Started', value: _when(latest.createdAt)),
              InspectorEntry(
                label: 'Steps done',
                value:
                    '${latest.steps.where((s) => s.status == 'completed').length} of ${latest.steps.length}',
                mono: false,
              ),
              InspectorEntry(
                label: 'Runs so far',
                value: '${runs.length}',
                mono: false,
              ),
            ],
    ),
  ]);
}

/// A preset: what it is for, and its settings one to a line.
ItemDetails presetDetails(Preset preset, {required String projectRoot}) {
  final settings = <InspectorEntry>[];
  void add(String key, Object? value) {
    if (value is Map) {
      for (final e in value.entries) {
        add('$key.${e.key}', e.value);
      }
    } else {
      settings.add(InspectorEntry(label: key, value: '$value'));
    }
  }

  for (final e in preset.config.entries) {
    add(e.key, e.value);
  }
  return ItemDetails('Preset', [
    InspectorSectionData(
      id: 'preset',
      title: 'PRESET',
      entries: [
        InspectorEntry(label: 'Name', value: preset.name, mono: false),
        InspectorEntry(
          label: 'For',
          value:
              [
                for (final (k, l) in presetKinds)
                  if (k == preset.kind) l,
              ].firstOrNull ??
              preset.kind,
          mono: false,
        ),
        if (preset.description.isNotEmpty)
          InspectorEntry(
            label: 'About',
            value: preset.description,
            mono: false,
          ),
        InspectorEntry(
          label: 'File',
          value: p.join(
            projectRoot,
            'workflows',
            'presets',
            preset.kind,
            '${preset.name}.json',
          ),
        ),
      ],
    ),
    InspectorSectionData(
      id: 'settings',
      title: 'SETTINGS',
      badgeCount: settings.length,
      entries: settings,
    ),
  ]);
}

/// The project's Python environment.
ItemDetails environmentDetails(Pal pal, ProjectPackages env) {
  final direct = env.packages.where((x) => x.direct).toList();
  return ItemDetails('Environment', [
    InspectorSectionData(
      id: 'environment',
      title: 'ENVIRONMENT',
      entries: [
        InspectorEntry(
          label: 'Status',
          value: !env.loaded
              ? 'reading…'
              : env.ready
              ? 'ready'
              : 'not made yet',
          mono: false,
          valueColor: env.ready ? pal.ok : null,
        ),
        if (env.ready) ...[
          InspectorEntry(
            label: 'Python',
            value: env.pythonVersion.isEmpty ? 'ready' : env.pythonVersion,
          ),
          InspectorEntry(label: 'Location', value: env.python),
          InspectorEntry(
            label: 'Packages',
            value: '${env.packages.length}',
            mono: false,
          ),
        ],
        if (env.busy != null)
          InspectorEntry(
            label: 'Now',
            value: env.busy!,
            mono: false,
            valueColor: pal.accent,
          ),
      ],
    ),
    if (direct.isNotEmpty)
      InspectorSectionData(
        id: 'added',
        title: 'ADDED BY YOU',
        badgeCount: direct.length,
        entries: [
          for (final x in direct)
            InspectorEntry(label: x.name, value: x.version),
        ],
      ),
  ]);
}

/// A training run: what it trained, how it went, and the settings it used.
ItemDetails trainingDetails(Pal pal, TrainingRun run) {
  Map<String, Object?> config;
  try {
    final decoded = jsonDecode(run.configJson);
    config = decoded is Map ? decoded.cast<String, Object?>() : const {};
  } on Object {
    config = const {};
  }
  Color? status = switch (run.status) {
    'completed' => pal.ok,
    'running' => pal.accent,
    'failed' => pal.err,
    _ => pal.warn,
  };
  return ItemDetails('Training', [
    InspectorSectionData(
      id: 'training',
      title: 'TRAINING',
      entries: [
        InspectorEntry(label: 'Name', value: run.name, mono: false),
        InspectorEntry(
          label: 'Status',
          value: run.status,
          mono: false,
          valueColor: status,
        ),
        InspectorEntry(label: 'Model', value: run.architecture, mono: false),
        InspectorEntry(label: 'Dataset', value: run.datasetName, mono: false),
        InspectorEntry(label: 'Epochs', value: '${run.epochs}', mono: false),
        if (run.bestValAcc != null)
          InspectorEntry(
            label: 'Best accuracy',
            value:
                '${(run.bestValAcc! * 100).toStringAsFixed(1)}% (epoch ${run.bestEpoch})',
            mono: false,
          ),
        if (run.modelName != null)
          InspectorEntry(label: 'Made', value: run.modelName!, mono: false),
        if (run.error != null)
          InspectorEntry(
            label: 'Error',
            value: run.error!,
            mono: false,
            valueColor: pal.err,
          ),
        InspectorEntry(label: 'Started', value: _when(run.createdAt)),
        InspectorEntry(label: 'Run folder', value: run.runDir),
      ],
    ),
    if (config.isNotEmpty)
      InspectorSectionData(
        id: 'settings',
        title: 'SETTINGS',
        badgeCount: config.length,
        entries: [
          for (final e in config.entries)
            if (e.value is! Map && e.key != 'name')
              InspectorEntry(label: e.key, value: '${e.value}'),
        ],
      ),
  ]);
}

/// A notebook file: where it is, how big, and what is in it.
ItemDetails notebookDetails(String path) {
  final file = File(path);
  var cells = 0, code = 0;
  String? language;
  try {
    final doc = jsonDecode(file.readAsStringSync());
    if (doc is Map) {
      final list = doc['cells'];
      if (list is List) {
        cells = list.length;
        code = list.where((c) => c is Map && c['cell_type'] == 'code').length;
      }
      final spec = (doc['metadata'] as Map?)?['kernelspec'];
      language = spec is Map
          ? '${spec['language'] ?? spec['name'] ?? ''}'
          : null;
    }
  } on Object {
    // A notebook that cannot be read has no counts.
  }
  final stat = file.existsSync() ? file.statSync() : null;
  return ItemDetails('Notebook', [
    InspectorSectionData(
      id: 'notebook',
      title: 'NOTEBOOK',
      entries: [
        InspectorEntry(
          label: 'Name',
          value: p.basenameWithoutExtension(path),
          mono: false,
        ),
        InspectorEntry(label: 'Location', value: path),
        if (stat != null) ...[
          InspectorEntry(label: 'Size', value: '${stat.size} B'),
          InspectorEntry(label: 'Changed', value: _when(stat.modified)),
        ],
        InspectorEntry(
          label: 'Cells',
          value: '$cells ($code code)',
          mono: false,
        ),
        if (language != null && language.isNotEmpty)
          InspectorEntry(label: 'Language', value: language, mono: false),
      ],
    ),
  ]);
}
