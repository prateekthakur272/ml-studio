import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show appErrorOf;

import 'workflow_models.dart';
import 'workflows_backend.dart';

/// The workflows of each project: what is saved, how each ran, and the way to save, run and cancel them. The definitions
/// are the project's files; this keeps nothing of its own.
class WorkflowsController extends ChangeNotifier {
  WorkflowsController(this.backend) {
    _changes = backend.changes().listen((projectId) {
      if (_loaded.contains(projectId)) unawaited(refreshRuns(projectId));
    });
  }

  final WorkflowsBackend backend;
  late final StreamSubscription<String> _changes;

  final _workflows = <String, List<WorkflowDef>>{};
  final _problems = <String, List<String>>{};
  final _runs = <String, List<WorkflowRunInfo>>{};
  final _loaded = <String>{};

  /// What went wrong the last time something was asked of the host, in words for the person; null when nothing did.
  String? error;

  List<WorkflowDef> workflowsOf(String projectId) =>
      _workflows[projectId] ?? const [];

  WorkflowDef? workflow(String projectId, String name) {
    for (final w in workflowsOf(projectId)) {
      if (w.name == name) return w;
    }
    return null;
  }

  /// The runs of any workflow of the project that are going on now.
  List<WorkflowRunInfo> runningOf(String projectId) => [
    for (final r in _runs[projectId] ?? const <WorkflowRunInfo>[])
      if (r.running) r,
  ];

  /// Files in the workflows folder that could not be read, with why.
  List<String> problemsOf(String projectId) => _problems[projectId] ?? const [];

  bool isLoaded(String projectId) => _loaded.contains(projectId);

  /// How each run of the workflow went, the latest first.
  List<WorkflowRunInfo> runsOf(String projectId, String name) => [
    for (final r in _runs[projectId] ?? const <WorkflowRunInfo>[])
      if (r.workflowName == name) r,
  ];

  /// Reads the folder and the runs again (also after a file was edited by hand).
  Future<void> load(String projectId) async {
    try {
      final listing = await backend.list(projectId);
      _workflows[projectId] = listing.workflows;
      _problems[projectId] = listing.problems;
      _runs[projectId] = await backend.runs(projectId);
      _loaded.add(projectId);
    } on Object catch (failure) {
      error = appErrorOf(failure, component: 'workflows').message;
    }
    notifyListeners();
  }

  Future<void> refreshRuns(String projectId) async {
    try {
      _runs[projectId] = await backend.runs(projectId);
    } on Object catch (failure) {
      error = appErrorOf(failure, component: 'workflows').message;
    }
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  /// Saves the workflow (as `replacing` when that is what it was called, renaming it). Null when saved; else what the host
  /// said is wrong with it.
  Future<String?> save(
    String projectId,
    WorkflowDef workflow, {
    String? replacing,
  }) async {
    try {
      await backend.save(projectId, workflow);
      if (replacing != null && replacing != workflow.name) {
        await backend.delete(projectId, replacing);
      }
    } on Object catch (failure) {
      return appErrorOf(failure, component: 'workflows').message;
    }
    await load(projectId);
    return null;
  }

  /// A new workflow with one empty training step, so it can be opened and filled in. Null when made.
  Future<String?> create(String projectId, String name) => save(
    projectId,
    WorkflowDef(
      name: name,
      steps: [
        WorkflowStep(id: 'train', kind: 'train', config: defaultsFor('train')),
      ],
    ),
  );

  Future<String?> remove(String projectId, String name) async {
    try {
      await backend.delete(projectId, name);
    } on Object catch (failure) {
      return appErrorOf(failure, component: 'workflows').message;
    }
    await load(projectId);
    return null;
  }

  /// Starts a saved workflow. Null when it started; else why not.
  Future<String?> start(String projectId, String name) async {
    try {
      await backend.start(projectId, name);
    } on Object catch (failure) {
      return appErrorOf(failure, component: 'workflows').message;
    }
    await refreshRuns(projectId);
    return null;
  }

  Future<void> cancel(String projectId, String workflowRunId) async {
    try {
      await backend.cancel(workflowRunId);
    } on Object catch (failure) {
      error = appErrorOf(failure, component: 'workflows').message;
    }
    await refreshRuns(projectId);
  }

  /// A forgotten project's workflows are read again when it is next opened.
  void forget(String projectId) {
    _workflows.remove(projectId);
    _problems.remove(projectId);
    _runs.remove(projectId);
    _loaded.remove(projectId);
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }
}

/// The settings a new step starts with, so what it will do is written down and can be seen.
Map<String, Object?> defaultsFor(String kind) => switch (kind) {
  'train' => {
    'model': 'resnet18',
    'epochs': 10,
    'batch_size': 32,
    'image_size': 224,
    'lr': 0.001,
    'optimizer': 'adamw',
    'device': 'auto',
    'augment': {'flip': true, 'color': false},
  },
  'evaluate' => {'confidence': 0.25, 'overlap': 0.45},
  _ => {},
};

/// A message for a run's status in words.
String describeStatus(String status) => switch (status) {
  'running' => 'Running',
  'completed' => 'Completed',
  'failed' => 'Failed',
  'cancelled' => 'Cancelled',
  'skipped' => 'Skipped',
  'pending' => 'Waiting',
  _ => status,
};
