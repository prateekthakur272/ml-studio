import 'package:ml_studio_domain/ml_studio_domain.dart';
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
    int limit = 60,
  });

  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  });
}

class WorkerDatasetBackend implements DatasetBackend {
  WorkerDatasetBackend(this.worker);

  final WorkerManager worker;

  @override
  bool get ready => worker.state == WorkerState.ready;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Start the Python worker, then retry.',
        component: 'datasets',
        recoverable: true,
      ));

  @override
  Future<DatasetDescription> describe(
    String path, {
    String options = '',
    bool refresh = false,
  }) async => _client.describeDataset(path, options: options, refresh: refresh);

  @override
  Future<SamplePage> samples(
    String path, {
    String options = '',
    String split = '',
    int? classIndex,
    bool problemsOnly = false,
    int offset = 0,
    int limit = 60,
  }) async => _client.listSamples(
    path,
    options: options,
    split: split,
    classIndex: classIndex,
    problemsOnly: problemsOnly,
    offset: offset,
    limit: limit,
  );

  @override
  Future<SampleDetail> sample(
    String path,
    int id, {
    String options = '',
    int maxSide = 320,
  }) async => _client.readSample(path, id, options: options, maxSide: maxSide);
}
