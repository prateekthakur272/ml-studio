import 'dart:async';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const trainTask = 'train.classifier';

/// What training needs from the worker, so tests can fake it.
abstract class TrainingBackend {
  bool get ready;

  /// Starts the task and follows it until it finishes.
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration);

  Future<void> cancel(String taskId);

  /// Where [project] keeps the newest run started as [appTask], or null.
  Future<String?> folderOf(String project, String appTask);

  /// Deletes what was kept of [appTask]'s runs: curves, log, checkpoints.
  Future<void> discard(String project, String appTask);
}

/// Training through the host (`crates/studio-host`): a run the host records, drives and keeps, in the project's
/// sandbox on the project's Python. The host decides the run's folder and where the model goes; what the app puts
/// in `run_dir` and `output_dir` is not used. The app's id for the training is kept in the run's settings
/// (`appTask`), which is how a resume finds its run again.
class HostTrainingBackend implements TrainingBackend {
  HostTrainingBackend(this.host, this.projects);

  final HostClient host;
  final HostProjects projects;
  final _runOfTask = <String, String>{};

  @override
  bool get ready => true;

  /// The host's runs started as [appTask], newest first.
  Future<List<Map>> _runsOf(String project, String appTask) async {
    final projectId = await projects.idOf(project);
    final runs = (await host.call('run_list', {'projectId': projectId}) as List)
        .cast<Map>();
    return [
      for (final r in runs)
        if ((r['config'] as Map?)?['appTask'] == appTask) r,
    ];
  }

  @override
  Future<String?> folderOf(String project, String appTask) async =>
      (await _runsOf(project, appTask)).firstOrNull?['runDir'] as String?;

  @override
  Future<void> discard(String project, String appTask) async {
    for (final run in await _runsOf(project, appTask)) {
      await host.call('run_delete', {'runId': run['id']});
    }
  }

  @override
  Stream<TaskUpdate> run(
    String taskId,
    Map<String, Object?> configuration,
  ) async* {
    try {
      final projectId = await projects.idOf('${configuration['project']}');
      await projects.mount(projectId, '${configuration['dataset']}');
      Map<String, Object?> started;
      if (configuration['resume'] == true) {
        // A resume is a new task; the run is found by the id it started with.
        final old = (await _runsOf(
          '${configuration['project']}',
          '${configuration['appTask'] ?? taskId}',
        )).firstOrNull;
        if (old == null) {
          throw AppError(
            ErrorCode.invalidRequest,
            'This training was not started in this project, so it cannot be resumed here.',
            component: 'training',
          );
        }
        started = (await host.call('run_resume', {'runId': old['id']}) as Map)
            .cast<String, Object?>();
      } else {
        final config = {
          for (final e in configuration.entries)
            if (!const {
              'project',
              'run_dir',
              'output_dir',
              'name',
            }.contains(e.key))
              e.key: e.value,
          'appTask': taskId,
        };
        started = (await host.call('run_start', {
          'start': {
            'projectId': projectId,
            'kind': 'train',
            'name': '${configuration['name']}',
            'config': config,
          },
        }) as Map).cast<String, Object?>();
      }
      final runId = '${started['id']}';
      _runOfTask[taskId] = runId;
      yield* followRun(host, runId);
    } on Object catch (error) {
      final app = appErrorOf(error, component: 'training');
      yield TaskUpdate(status: TaskStatus.failed, error: app.message);
    } finally {
      _runOfTask.remove(taskId);
    }
  }

  @override
  Future<void> cancel(String taskId) async {
    final runId = _runOfTask[taskId];
    if (runId != null) await host.call('run_cancel', {'runId': runId});
  }
}
