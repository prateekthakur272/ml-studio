import 'dart:async';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

const envSync = 'project_env.sync';
const envAdd = 'project_env.add';
const envRemove = 'project_env.remove';
const envList = 'project_env.list';
const envSearch = 'project_env.search';

/// What the package manager needs from the worker, so tests can fake it.
abstract interface class PackagesBackend {
  bool get ready;

  /// Starts the task and follows it until it finishes.
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  );

  Future<void> cancel(String taskId);
}

/// The project's Python environment through the host (`crates/studio-host`):
/// the same changes, made and followed there, with `uv`. Searching the package
/// index is not a host command yet, so a search says so.
class HostPackagesBackend implements PackagesBackend {
  HostPackagesBackend(this.host, this.projects);

  final HostClient host;
  final HostProjects projects;
  final _projectOfTask = <String, String>{};

  @override
  bool get ready => true;

  static Map<String, Object?> _details(Object? state) {
    final s = (state as Map?)?.cast<String, Object?>() ?? const {};
    return {
      'ready': s['ready'] == true,
      'python': s['python'] ?? '',
      'python_version': '',
      'packages': s['packages'] ?? const [],
    };
  }

  @override
  Stream<TaskUpdate> run(
    String taskId,
    String type,
    Map<String, Object?> configuration,
  ) async* {
    final root = '${configuration['project']}';
    try {
      final projectId = await projects.idOf(root);
      if (type == envList) {
        final state = await host.call('env_state', {'projectId': projectId});
        yield TaskUpdate(
          status: TaskStatus.completed,
          details: _details(state),
        );
        return;
      }
      if (type == envSearch) {
        yield const TaskUpdate(
          status: TaskStatus.completed,
          details: {
            'results': [],
            'note':
                'Searching for packages is not available yet. '
                'Add one by its name instead.',
          },
        );
        return;
      }
      final change = switch (type) {
        envSync => {
          'kind': 'create',
          'extras': [...?(configuration['packages'] as List?)?.cast<String>()],
        },
        envAdd => {
          'kind': 'add',
          'requirements': [
            ...(configuration['requirements'] as List).cast<String>(),
          ],
        },
        envRemove => {
          'kind': 'remove',
          'names': [...(configuration['names'] as List).cast<String>()],
        },
        _ => throw AppError(
          ErrorCode.invalidRequest,
          'The host does not know the change "$type".',
          component: 'packages',
        ),
      };
      _projectOfTask[taskId] = projectId;
      // Listen before starting, so nothing it says is missed.
      final finished = host.events.firstWhere(
        (e) =>
            e.name == 'env://finished' &&
            (e.payload as Map)['projectId'] == projectId,
      );
      final lines = StreamController<String>();
      final sub = host.events
          .where(
            (e) =>
                e.name == 'env://progress' &&
                (e.payload as Map)['projectId'] == projectId,
          )
          .listen((e) => lines.add('${(e.payload as Map)['line']}'));
      final ended = finished.whenComplete(() async {
        await sub.cancel();
        await lines.close();
      });
      await host.call('env_run', {'projectId': projectId, 'change': change});
      await for (final line in lines.stream) {
        yield TaskUpdate(log: line);
      }
      final end = (await ended).payload as Map;
      if (end['cancelled'] == true) {
        yield const TaskUpdate(status: TaskStatus.cancelled);
      } else if (end['error'] != null) {
        yield TaskUpdate(status: TaskStatus.failed, error: '${end['error']}');
      } else {
        yield TaskUpdate(
          status: TaskStatus.completed,
          progress: 1,
          details: _details(end['state']),
        );
      }
    } on Object catch (error) {
      final app = appErrorOf(error, component: 'packages');
      yield TaskUpdate(status: TaskStatus.failed, error: app.message);
    } finally {
      _projectOfTask.remove(taskId);
    }
  }

  @override
  Future<void> cancel(String taskId) async {
    final projectId = _projectOfTask[taskId];
    if (projectId != null) {
      await host.call('env_cancel', {'projectId': projectId});
    }
  }
}
