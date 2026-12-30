import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'workflow_models.dart';

/// What the workflows screen needs from the host, so tests can fake it.
abstract interface class WorkflowsBackend {
  Future<WorkflowListing> list(String projectId);
  Future<void> save(String projectId, WorkflowDef workflow);
  Future<void> delete(String projectId, String name);
  Future<WorkflowRunInfo> start(String projectId, String name);
  Future<void> cancel(String workflowRunId);
  Future<List<WorkflowRunInfo>> runs(String projectId);

  /// The project whose workflow runs changed, each time one does.
  Stream<String> changes();
}

/// Workflows through the host (`crates/studio-host`): the definitions are files in the project's `workflows` folder,
/// the runs are kept by the app, and a running workflow announces itself with `workflows://changed`.
class HostWorkflowsBackend implements WorkflowsBackend {
  HostWorkflowsBackend(this.host);

  final HostClient host;

  @override
  Future<WorkflowListing> list(String projectId) async {
    final listing = (await host.call('workflow_list', {
      'projectId': projectId,
    }) as Map).cast<String, Object?>();
    return WorkflowListing(
      [
        for (final w in (listing['workflows'] as List? ?? const []))
          WorkflowDef.fromJson((w as Map).cast<String, Object?>()),
      ],
      [
        for (final p in (listing['problems'] as List? ?? const []))
          _problem((p as Map).cast<String, Object?>()),
      ],
    );
  }

  static String _problem(Map<String, Object?> p) {
    final where = p['line'] == null
        ? ''
        : ' line ${p['line']}${p['column'] == null ? '' : ', column ${p['column']}'}';
    return '${p['file']}$where: ${p['message']}';
  }

  @override
  Future<void> save(String projectId, WorkflowDef workflow) => host.call(
    'workflow_save',
    {'projectId': projectId, 'workflow': workflow.toJson()},
  );

  @override
  Future<void> delete(String projectId, String name) =>
      host.call('workflow_delete', {'projectId': projectId, 'name': name});

  @override
  Future<WorkflowRunInfo> start(String projectId, String name) async =>
      WorkflowRunInfo.fromJson(
        ((await host.call('workflow_start', {
          'projectId': projectId,
          'name': name,
        })) as Map).cast<String, Object?>(),
      );

  @override
  Future<void> cancel(String workflowRunId) =>
      host.call('workflow_cancel', {'workflowRunId': workflowRunId});

  @override
  Future<List<WorkflowRunInfo>> runs(String projectId) async => [
    for (final r
        in (await host.call('workflow_runs', {'projectId': projectId}) as List))
      WorkflowRunInfo.fromJson((r as Map).cast<String, Object?>()),
  ];

  @override
  Stream<String> changes() => host.events
      .where((e) => e.name == 'workflows://changed')
      .map((e) => '${(e.payload as Map)['projectId']}');
}
