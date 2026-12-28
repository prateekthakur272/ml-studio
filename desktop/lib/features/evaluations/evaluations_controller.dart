import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/sqlite_repositories.dart' show newId;
import '../datasets/datasets_controller.dart';
import '../models/models_controller.dart';
import 'evaluation_backend.dart';

const runTabPrefix = 'run:';
const compareTabPrefix = 'compare:';

/// The evaluation runs of each project.
class EvaluationsController extends ChangeNotifier {
  EvaluationsController(
    this._repository,
    this.backend,
    this.datasets,
    this.models,
    this._log, {
    Future<String> Function(String path)? readFile,
  }) : _readFile = readFile ?? ((path) => File(path).readAsString());

  final EvaluationRepository _repository;
  final EvaluationBackend backend;
  final DatasetsController datasets;
  final ModelsController models;
  final LogStore _log;
  final Future<String> Function(String path) _readFile;

  final _byProject = <String, List<EvaluationRun>>{};

  /// Progress of the runs going on now, 0 to 1.
  final progress = <String, double>{};
  final _results = <String, Future<Map<String, dynamic>>>{};

  /// Runs ticked for comparison.
  final compared = <String>{};

  List<EvaluationRun>? runsOf(String projectId) => _byProject[projectId];

  EvaluationRun? entry(String id) {
    for (final runs in _byProject.values) {
      for (final run in runs) {
        if (run.id == id) return run;
      }
    }
    return null;
  }

  Future<void> load(String projectId) async {
    final stored = await _repository.list(projectId);
    // A run recorded as running that nothing is following ended with the app.
    for (var i = 0; i < stored.length; i++) {
      if (stored[i].status == 'running' &&
          !progress.containsKey(stored[i].id)) {
        stored[i] = stored[i].finished('interrupted');
        await _repository.save(stored[i]);
      }
    }
    _byProject[projectId] = stored;
    notifyListeners();
  }

  /// Runs to completion, saving the run as it starts and as it ends.
  Future<void> start(
    Project project, {
    required Dataset dataset,
    required Artifact model,
    required String split,
    required Map<String, Object?> options,
    List<int?>? mapping,
    double confidence = 0.25,
    double overlap = 0.45,

    /// Replaces the dataset's own options (a split chosen elsewhere).
    String? optionsOverride,
  }) async {
    final id = newId();
    var run = EvaluationRun(
      id: id,
      projectId: project.id,
      modelName: model.displayName,
      datasetId: dataset.id,
      datasetName: dataset.name,
      task: dataset.task,
      split: split,
      status: 'running',
      resultPath: p.join(project.rootPath, 'runs', '$id.json'),
      createdAt: DateTime.now().toUtc(),
    );
    progress[id] = 0;
    await _save(run);
    try {
      await for (final update in backend.run(id, {
        'model': Uri.parse(model.uri).toFilePath(),
        'dataset': dataset.path,
        'dataset_options': optionsOverride ?? optionsOf(dataset),
        'split': split,
        'options': options,
        'mapping': ?mapping,
        'confidence': confidence,
        'overlap': overlap,
        'output': run.resultPath,
      })) {
        if (update.progress case final value?) {
          progress[id] = value;
          notifyListeners();
        }
        switch (update.status) {
          case TaskStatus.completed:
            final found = await result(run);
            run = run.finished(
              'completed',
              metricsJson: jsonEncode(found['metrics']),
            );
          case TaskStatus.failed:
            run = run.finished('failed', error: update.error);
          case TaskStatus.cancelled:
            run = run.finished('cancelled');
          default:
        }
      }
      if (run.status == 'running') {
        run = run.finished('interrupted', error: 'The worker stopped.');
      }
    } on Object catch (failure) {
      final message = failure is AppError ? failure.message : '$failure';
      run = run.finished('failed', error: message);
    }
    progress.remove(id);
    _log.record(
      run.status == 'failed' ? 'error' : 'info',
      'evaluations',
      'EVALUATION_${run.status.toUpperCase()}',
      run.error ?? '${run.modelName} on ${run.datasetName}',
      taskId: id,
    );
    await _save(run);
  }

  /// The result file of a completed run.
  Future<Map<String, dynamic>> result(EvaluationRun run) =>
      _results[run.id] ??= _readFile(run.resultPath)
          .then((text) => jsonDecode(text) as Map<String, dynamic>)
          .catchError((Object failure) {
            _results.remove(run.id);
            throw failure;
          });

  Future<void> cancel(String runId) async {
    try {
      await backend.cancel(runId);
    } on AppError catch (failure) {
      _log.record('error', 'evaluations', failure.code.wireName, runId);
    }
  }

  /// Removes the run and the result file the app made for it.
  Future<void> remove(EvaluationRun run) async {
    await _repository.remove(run.projectId, run.id);
    final file = File(run.resultPath);
    if (p.basename(run.resultPath) == '${run.id}.json' && file.existsSync()) {
      file.deleteSync();
    }
    compared.remove(run.id);
    _results.remove(run.id);
    _byProject[run.projectId] = await _repository.list(run.projectId);
    notifyListeners();
  }

  void toggleCompare(String runId) {
    if (!compared.remove(runId)) compared.add(runId);
    notifyListeners();
  }

  void forget(String projectId) {
    _byProject.remove(projectId);
    notifyListeners();
  }

  Future<void> _save(EvaluationRun run) async {
    await _repository.save(run);
    _byProject[run.projectId] = await _repository.list(run.projectId);
    notifyListeners();
  }
}
