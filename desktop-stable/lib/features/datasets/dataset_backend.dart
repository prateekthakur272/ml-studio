import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// What the datasets feature needs from the worker, so tests can fake it.
abstract class DatasetBackend {
  bool get ready;

  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  });

  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 50,
  });

  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  });
}

/// Datasets through the host (`crates/studio-host`): the project in front reads the dataset by its path, in the
/// sandbox, read-only. The host asks that a dataset be mounted first; choosing it in the app is that decision, so
/// it is recorded the first time a path is used.
class HostDatasetBackend implements DatasetBackend {
  HostDatasetBackend(this.host, this.projects);

  final HostClient host;
  final HostProjects projects;

  @override
  bool get ready => true;

  Future<T> _on<T>(
    String path,
    Future<T> Function(String projectId) go, {
    bool remount = false,
  }) async {
    try {
      final projectId = await projects.currentId();
      if (remount) projects.forgetMount(projectId, path);
      await projects.mount(projectId, path);
      return await go(projectId);
    } on Object catch (error) {
      throw appErrorOf(error, component: 'datasets');
    }
  }

  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) => _on(
    path,
    (id) async => descriptionFromHost(
      await host.call('dataset_describe', {
        'projectId': id,
        'path': path,
        'options': options,
        'refresh': refresh,
      }),
    ),
    remount: refresh,
  );

  @override
  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 50,
  }) => _on(
    path,
    (id) async => pageFromHost(
      await host.call('dataset_samples', {
        'projectId': id,
        'path': path,
        'options': options,
        'split': split,
        'classIndex': classIndex,
        'problemsOnly': problemsOnly,
        'offset': offset,
        'limit': limit,
      }),
    ),
  );

  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) => _on(
    path,
    (projectId) async => sampleFromHost(
      await host.call('dataset_sample', {
        'projectId': projectId,
        'path': path,
        'options': options,
        'sampleId': id,
        'maxSide': maxSide,
      }),
    ),
  );
}
