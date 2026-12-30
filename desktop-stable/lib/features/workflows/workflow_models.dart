import 'dart:convert';

/// The kinds of step a workflow has, as the host knows them.
const workflowKinds = <(String, String)>[
  ('train', 'Training'),
  ('evaluate', 'Evaluation'),
];

const workflowTabPrefix = 'workflow:';

/// JSON with the keys sorted, so two settings that say the same compare equal whatever order they were written in.
String canonical(Object? value) {
  if (value is List) return '[${value.map(canonical).join(',')}]';
  if (value is Map) {
    final keys = value.keys.map((k) => '$k').toList()..sort();
    return '{${[for (final k in keys) '${jsonEncode(k)}:${canonical(value[k])}'].join(',')}}';
  }
  return jsonEncode(value);
}

Object? _copy(Object? value) => switch (value) {
  Map() => {for (final e in value.entries) '${e.key}': _copy(e.value)},
  List() => [for (final item in value) _copy(item)],
  _ => value,
};

/// One run a workflow starts, with the settings that run takes. A setting may be `{"from": <step id>}`: the output of
/// that step.
class WorkflowStep {
  WorkflowStep({
    required this.id,
    required this.kind,
    List<String>? needs,
    Map<String, Object?>? config,
  }) : needs = needs ?? [],
       config = config ?? {};

  String id;
  final String kind;
  List<String> needs;
  Map<String, Object?> config;

  factory WorkflowStep.fromJson(Map<String, Object?> json) => WorkflowStep(
    id: '${json['id']}',
    kind: '${json['kind']}',
    needs: [for (final n in (json['needs'] as List? ?? const [])) '$n'],
    config: _copy(json['config'] ?? const {}) as Map<String, Object?>,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'needs': needs,
    'config': config,
  };

  WorkflowStep copy() => WorkflowStep.fromJson(toJson());
}

class WorkflowDef {
  WorkflowDef({required this.name, List<WorkflowStep>? steps})
    : steps = steps ?? [];

  String name;
  List<WorkflowStep> steps;

  factory WorkflowDef.fromJson(Map<String, Object?> json) => WorkflowDef(
    name: '${json['name']}',
    steps: [
      for (final s in (json['steps'] as List? ?? const []))
        WorkflowStep.fromJson((s as Map).cast<String, Object?>()),
    ],
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'steps': [for (final s in steps) s.toJson()],
  };

  WorkflowDef copy() => WorkflowDef.fromJson(toJson());

  /// True when both say the same.
  bool sameAs(WorkflowDef other) =>
      canonical(toJson()) == canonical(other.toJson());

  /// A free id for a new step: `train`, `train-2`, `train-3`...
  String freshId(String kind) {
    final taken = {for (final s in steps) s.id};
    if (!taken.contains(kind)) return kind;
    for (var n = 2; ; n++) {
      if (!taken.contains('$kind-$n')) return '$kind-$n';
    }
  }

  /// The steps that `id` could wait for: every other step that does not (directly or not) wait for `id`.
  List<String> possibleNeeds(String id) {
    final needsOf = {for (final s in steps) s.id: s.needs};
    bool dependsOnMe(String other, Set<String> seen) {
      if (!seen.add(other)) return false;
      return (needsOf[other] ?? const []).any(
        (n) => n == id || dependsOnMe(n, seen),
      );
    }

    return [
      for (final s in steps)
        if (s.id != id && !dependsOnMe(s.id, {})) s.id,
    ];
  }

  /// Renames a step and what points at it (`needs`, and `{"from": id}` in any step's settings).
  void renameStep(String from, String to) {
    for (final step in steps) {
      if (step.id == from) step.id = to;
      step.needs = [for (final n in step.needs) n == from ? to : n];
      step.config = _renamed(step.config, from, to) as Map<String, Object?>;
    }
  }

  static Object? _renamed(Object? value, String from, String to) {
    if (value is Map) {
      if (value.length == 1 && value['from'] == from) return {'from': to};
      return {
        for (final e in value.entries) '${e.key}': _renamed(e.value, from, to),
      };
    }
    if (value is List) return [for (final i in value) _renamed(i, from, to)];
    return value;
  }

  /// What is wrong that can be told without asking the host, in words for the person; empty when it can be saved.
  List<String> problems() {
    final found = <String>[];
    if (!RegExp(r'^[A-Za-z0-9_\- ]{1,60}$').hasMatch(name) ||
        name != name.trim()) {
      found.add('The name is 1 to 60 letters, digits, spaces, - or _.');
    }
    if (steps.isEmpty) found.add('A workflow needs at least one step.');
    final seen = <String>{};
    for (final s in steps) {
      if (!RegExp(r'^[a-z0-9_\-]{1,40}$').hasMatch(s.id)) {
        found.add(
          'Step "${s.id}": the id is 1 to 40 lower case letters, digits, - or _.',
        );
      } else if (!seen.add(s.id)) {
        found.add('Two steps are called "${s.id}".');
      }
    }
    return found;
  }
}

class WorkflowStepState {
  const WorkflowStepState({
    required this.id,
    required this.status,
    this.runId,
    this.output,
    this.error,
  });

  final String id;

  /// `pending`, `running`, `completed`, `failed`, `cancelled` or `skipped`.
  final String status;
  final String? runId;
  final String? output;
  final String? error;
}

/// One time a workflow was run, and how each step went.
class WorkflowRunInfo {
  const WorkflowRunInfo({
    required this.id,
    required this.workflowName,
    required this.status,
    required this.createdAt,
    required this.steps,
  });

  final String id;
  final String workflowName;

  /// `running`, `completed`, `failed` or `cancelled`.
  final String status;
  final DateTime createdAt;
  final List<WorkflowStepState> steps;

  bool get running => status == 'running';

  factory WorkflowRunInfo.fromJson(Map<String, Object?> json) {
    final state = (json['state'] as Map?)?.cast<String, Object?>() ?? const {};
    return WorkflowRunInfo(
      id: '${json['id']}',
      workflowName: '${json['workflowName']}',
      status: '${json['status']}',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as num?)?.toInt() ?? 0,
      ),
      steps: [
        for (final s in (state['steps'] as List? ?? const []))
          if (s is Map && s['id'] is String)
            WorkflowStepState(
              id: s['id'] as String,
              status: '${s['status']}',
              runId: s['runId'] as String?,
              output: s['output'] as String?,
              error: s['error'] as String?,
            ),
      ],
    );
  }
}

/// What the workflows folder holds: the workflows that can be read, and the files that could not be (with why).
class WorkflowListing {
  const WorkflowListing(this.workflows, this.problems);

  final List<WorkflowDef> workflows;
  final List<String> problems;
}
