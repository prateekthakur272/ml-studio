import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/sqlite_repositories.dart' show newId;
import 'dataset_backend.dart';

const datasetTabPrefix = 'dataset:';

/// The request options that carry a project's split to the worker.
String optionsOf(Dataset dataset) => dataset.splitJson == null
    ? ''
    : jsonEncode({'split': jsonDecode(dataset.splitJson!)});

AppError _asError(Object failure) => failure is AppError
    ? failure
    : AppError(
        ErrorCode.internalError,
        'The dataset could not be read.',
        component: 'datasets',
        details: '$failure',
      );

/// The datasets of each project and the views of those that are open.
class DatasetsController extends ChangeNotifier {
  DatasetsController(
    this._repository,
    this.backend,
    this._log, {
    required this.pickFolder,
    required this.pickFile,
  });

  final DatasetRepository _repository;
  final DatasetBackend backend;
  final LogStore _log;
  final Future<String?> Function() pickFolder;
  final Future<String?> Function() pickFile;

  final _byProject = <String, List<Dataset>>{};
  final _views = <String, DatasetViewController>{};
  bool adding = false;
  AppError? error;

  List<Dataset>? datasetsOf(String projectId) => _byProject[projectId];

  Dataset? entry(String id) {
    for (final datasets in _byProject.values) {
      for (final dataset in datasets) {
        if (dataset.id == id) return dataset;
      }
    }
    return null;
  }

  Future<void> load(String projectId) => _run(() async {
    _byProject[projectId] = await _repository.list(projectId);
  });

  /// Reads the dataset first, so only one that can be read is registered.
  Future<void> add(Project project, String path) async {
    if (adding) return;
    adding = true;
    notifyListeners();
    await _run(() async {
      final found = await backend.describe(path, refresh: true);
      await _repository.save(
        Dataset(
          id: newId(),
          projectId: project.id,
          name: p.basename(path),
          path: p.normalize(path),
          format: found.format,
          task: found.task,
          sampleCount: found.sampleCount,
          classCount: found.classes.length,
          fingerprint: found.fingerprint,
          createdAt: DateTime.now().toUtc(),
        ),
      );
      _log.record('info', 'datasets', 'DATASET_ADDED', p.basename(path));
      _byProject[project.id] = await _repository.list(project.id);
    });
    adding = false;
    notifyListeners();
  }

  Future<void> remove(String projectId, String datasetId) => _run(() async {
    await _repository.remove(projectId, datasetId);
    closeView(datasetId);
    _byProject[projectId] = await _repository.list(projectId);
  });

  DatasetViewController? view(String id) => _views[id];

  DatasetViewController open(Dataset dataset) =>
      _views[dataset.id] ??= DatasetViewController(backend, dataset, _saveSplit)
        ..load();

  Future<void> _saveSplit(Dataset changed) => _run(() async {
    await _repository.save(changed);
    _byProject[changed.projectId] = await _repository.list(changed.projectId);
  });

  void closeView(String id) => _views.remove(id)?.dispose();

  void forget(String projectId) {
    for (final dataset in _byProject.remove(projectId) ?? const <Dataset>[]) {
      closeView(dataset.id);
    }
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    error = null;
    try {
      await action();
    } on Object catch (failure) {
      error = _asError(failure);
      _log.record(
        'error',
        'datasets',
        error!.code.wireName,
        '${error!.diagnosticId} ${error!.details ?? error!.message}',
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final view in _views.values) {
      view.dispose();
    }
    super.dispose();
  }
}

enum DatasetSection {
  samples('Samples'),
  statistics('Statistics'),
  problems('Problems'),
  split('Split');

  const DatasetSection(this.label);
  final String label;
}

/// One open dataset: its description, the filtered page of samples and their
/// thumbnails.
class DatasetViewController extends ChangeNotifier {
  DatasetViewController(this._backend, this.dataset, this._save);

  static const pageSize = 60;

  final DatasetBackend _backend;
  final Future<void> Function(Dataset) _save;
  Dataset dataset;

  DatasetSection section = DatasetSection.samples;
  DatasetDescription? description;
  SamplePage? page;
  AppError? error;
  String split = '';
  int? classIndex;
  bool problemsOnly = false;
  int offset = 0;

  /// The files differ from what was recorded when the dataset was added.
  bool get changed =>
      description != null && description!.fingerprint != dataset.fingerprint;

  final _thumbnails = <int, Future<SampleDetail>>{};
  int _generation = 0;
  bool _disposed = false;

  Future<void> load({bool refresh = false}) async {
    final generation = ++_generation;
    error = null;
    description = null;
    page = null;
    _thumbnails.clear();
    _notify();
    try {
      final found = await _backend.describe(
        dataset.path,
        options: optionsOf(dataset),
        refresh: refresh,
      );
      if (_disposed || generation != _generation) return;
      description = found;
      await _loadPage(generation);
    } on Object catch (failure) {
      if (_disposed || generation != _generation) return;
      error = _asError(failure);
      _notify();
    }
  }

  Future<void> _loadPage(int generation) async {
    final found = await _backend.samples(
      dataset.path,
      options: optionsOf(dataset),
      split: split,
      classIndex: classIndex,
      problemsOnly: problemsOnly,
      offset: offset,
      limit: pageSize,
    );
    if (_disposed || generation != _generation) return;
    page = found;
    _notify();
  }

  /// Changes a filter or the page, then lists again.
  Future<void> filter({
    String? split,
    int? classIndex,
    bool allClasses = false,
    bool? problemsOnly,
    int? offset,
  }) async {
    this.split = split ?? this.split;
    this.classIndex = allClasses ? null : classIndex ?? this.classIndex;
    this.problemsOnly = problemsOnly ?? this.problemsOnly;
    this.offset = offset ?? 0;
    final generation = ++_generation;
    page = null;
    _notify();
    try {
      await _loadPage(generation);
    } on Object catch (failure) {
      if (_disposed || generation != _generation) return;
      error = _asError(failure);
      _notify();
    }
  }

  Future<SampleDetail> thumbnail(int id) => _thumbnails[id] ??= _backend.sample(
    dataset.path,
    id,
    options: optionsOf(dataset),
  );

  Future<SampleDetail> full(int id) => _backend.sample(
    dataset.path,
    id,
    options: optionsOf(dataset),
    maxSide: 1280,
  );

  void show(DatasetSection value) {
    section = value;
    _notify();
  }

  /// Null restores the dataset's own split. Shares are fractions adding to 1.
  Future<void> setSplit(Map<String, num>? shares) async {
    dataset = shares == null
        ? dataset.copyWith(clearSplit: true)
        : dataset.copyWith(splitJson: jsonEncode(shares));
    split = '';
    offset = 0;
    await _save(dataset);
    await load();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
