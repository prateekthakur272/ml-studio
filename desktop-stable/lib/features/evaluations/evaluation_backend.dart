import 'dart:async';
import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const evaluateTask = 'evaluate.model';

/// What evaluation needs from the worker, so tests can fake it.
abstract class EvaluationBackend {
  bool get ready;

  Future<ModelSignature> describe(String modelPath);

  /// Starts the task and follows it until it finishes.
  Stream<TaskUpdate> run(String taskId, Map<String, Object?> configuration);

  Future<void> cancel(String taskId);
}

/// Evaluation through the host (`crates/studio-host`): a run it records and drives in the project's sandbox. The host
/// decides where the result is written; when the run ends it is copied to the file the app asked for, which is where
/// the app reads it.
class HostEvaluationBackend implements EvaluationBackend {
  HostEvaluationBackend(this.worker, this.host, this.projects);

  /// For the model's signature, which the playground and the evaluation share.
  final WorkerManager worker;
  final HostClient host;
  final HostProjects projects;
  final _runOfTask = <String, String>{};

  @override
  bool get ready => true;

  @override
  Future<ModelSignature> describe(String modelPath) async {
    final client = worker.client;
    if (client == null) {
      throw AppError(
        ErrorCode.workerDisconnected,
        'The Python runtime is not ready.',
        component: 'evaluations',
        recoverable: true,
      );
    }
    return client.describeModel(modelPath);
  }

  @override
  Stream<TaskUpdate> run(
    String taskId,
    Map<String, Object?> configuration,
  ) async* {
    try {
      final projectId = await projects.currentId();
      await projects.mount(projectId, '${configuration['dataset']}');
      await projects.allow(projectId, '${configuration['model']}');
      final wanted = configuration['output'] as String?;
      final config = {
        for (final e in configuration.entries)
          if (e.key != 'output') e.key: e.value,
        'appTask': taskId,
      };
      final started = (await host.call('run_start', {
        'start': {
          'projectId': projectId,
          'kind': 'evaluate',
          'name': 'evaluation',
          'config': config,
        },
      }) as Map).cast<String, Object?>();
      final runId = '${started['id']}';
      _runOfTask[taskId] = runId;
      await for (final update in followRun(host, runId)) {
        if (update.status == TaskStatus.completed && wanted != null) {
          final made = update.output;
          if (made == null) {
            yield const TaskUpdate(
              status: TaskStatus.failed,
              error: 'The evaluation made no result.',
            );
            return;
          }
          File(wanted).parent.createSync(recursive: true);
          File(made).copySync(wanted);
        }
        yield update;
      }
    } on Object catch (error) {
      final app = appErrorOf(error, component: 'evaluations');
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
