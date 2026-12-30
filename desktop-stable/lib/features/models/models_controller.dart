import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/workspace_state.dart';
import 'model_backend.dart';
import 'model_formats.dart';
import 'model_view_controller.dart';
import 'tensors/tensor_browser_controller.dart';

typedef ModelEntry = (Artifact, ModelRecord);

/// The size and modification time of a file, to tell whether it is the one a view was saved for.
String? fileSignature(String path) {
  try {
    final stat = File(path).statSync();
    if (stat.type != FileSystemEntityType.file) return null;
    return '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
  } on FileSystemException {
    return null;
  }
}

const modelTabPrefix = 'model:';

/// Imported models per project, and the viewers of open model tabs.
class ModelsController extends ChangeNotifier {
  ModelsController(
    this._repository,
    this.worker,
    this._log, {
    ModelBackend? backend,
  }) : backend = backend ?? RuntimeModelBackend(worker) {
    // The runtime says which formats exist; learn them whenever it connects.
    _workerChanges = worker.changes.listen((_) => _learnFormats());
    _learnFormats();
  }

  late final StreamSubscription<WorkerState> _workerChanges;

  void _learnFormats() {
    final info = worker.info;
    if (worker.state != WorkerState.ready || info == null) return;
    updateFormatCatalog(info.formats);
    notifyListeners();
  }

  final ArtifactRepository _repository;
  final WorkerManager worker;
  final ModelBackend backend;
  final LogStore _log;

  final _byProject = <String, List<ModelEntry>>{};
  final _viewers = <String, ModelViewController>{};
  final _browsers = <String, TensorBrowserController>{};

  /// Projects with an import in progress.
  final importing = <String>{};
  AppError? error;

  List<ModelEntry>? modelsOf(String projectId) => _byProject[projectId];

  ModelEntry? entry(String artifactId) {
    for (final entries in _byProject.values) {
      for (final entry in entries) {
        if (entry.$1.id == artifactId) return entry;
      }
    }
    return null;
  }

  bool get canImport =>
      backend.ready &&
      readableFormats(backend.supportedFormats ?? const []).isNotEmpty;

  /// Why the model cannot be run, or null when the playground can open it.
  String? playgroundBlocked(Artifact artifact) =>
      playgroundBlockedReason(artifact.format, backend.supportedOperations);

  /// Asks the worker what a file is, without registering anything. Throws
  /// [AppError] when it refuses.
  Future<ArtifactInspection> inspect(String path) async {
    try {
      return await backend.inspect(path);
    } on AppError catch (failure) {
      _logFailure(failure);
      rethrow;
    }
  }

  /// See [ModelBackend.convertToOnnx]. Needs the user's consent.
  Future<String> convertToOnnx(
    String source,
    String outputDir, {
    required String project,
    List<int>? inputShape,
    Future<void>? cancelWhen,
  }) async {
    _log.record('info', 'models', 'CONVERSION_STARTED', p.basename(source));
    try {
      return await backend.convertToOnnx(
        source,
        outputDir,
        project: project,
        inputShape: inputShape,
        cancelWhen: cancelWhen,
      );
    } on AppError catch (failure) {
      _logFailure(failure);
      rethrow;
    }
  }

  /// See [ModelBackend.weightsToOnnx]. Nothing in the file runs, so no consent is needed.
  Future<String> weightsToOnnx(
    String source,
    String outputDir, {
    required String project,
    String? architecture,
    List<String>? classNames,
    int imageSize = 224,
    Future<void>? cancelWhen,
  }) async {
    _log.record(
      'info',
      'models',
      'WEIGHTS_CONVERSION_STARTED',
      p.basename(source),
    );
    try {
      return await backend.weightsToOnnx(
        source,
        outputDir,
        project: project,
        architecture: architecture,
        classNames: classNames,
        imageSize: imageSize,
        cancelWhen: cancelWhen,
      );
    } on AppError catch (failure) {
      _logFailure(failure);
      rethrow;
    }
  }

  /// See [ModelBackend.loadPickled]. Needs the user's consent.
  Future<String> loadPickled(
    String source,
    String outputDir, {
    required String project,
    Future<void>? cancelWhen,
  }) async {
    _log.record('info', 'models', 'SANDBOX_LOAD_STARTED', p.basename(source));
    try {
      return await backend.loadPickled(
        source,
        outputDir,
        project: project,
        cancelWhen: cancelWhen,
      );
    } on AppError catch (failure) {
      _logFailure(failure);
      rethrow;
    }
  }

  /// How many tensors the file lists (the inspection does not say), or null
  /// when that cannot be found out.
  Future<int?> countTensors(String path) async {
    try {
      return await _count(await backend.getGraph(path));
    } catch (_) {
      return null;
    }
  }

  static Future<int> _count(Uint8List bytes) => Isolate.run(
    () =>
        ModelIr.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)
            .graphs
            .first
            .initializers
            .length,
  );

  Future<void> load(String projectId) => _run(() async {
    _byProject[projectId] = await _repository.list(projectId);
  });

  /// Puts the model in the project: a file that is already in the project's artifacts folder stays where it is, any other is
  /// copied there. The source file is never modified.
  Future<bool> import(
    Project project,
    String sourcePath, {
    ArtifactInspection? inspection,
  }) async {
    if (!importing.add(project.id)) return false;
    notifyListeners();
    File? copied;
    final succeeded = await _run(() async {
      // Inspect first, so a bad file is never copied or registered.
      final found = inspection ?? await backend.inspect(sourcePath);
      var path = p.normalize(sourcePath);
      final inside = ['models', 'weights'].any(
        (folder) =>
            p.isWithin(p.join(project.rootPath, 'artifacts', folder), path),
      );
      if (!inside) {
        copied = await _copyIntoProject(
          project,
          path,
          weights: found.artifactKind == 'weights_only',
        );
        path = copied!.path;
      }
      final now = DateTime.now().toUtc();
      // A model is identified by its path from the project's folder.
      final artifactId = p
          .relative(path, from: project.rootPath)
          .replaceAll('\\', '/');
      await _repository.add(
        Artifact(
          id: artifactId,
          projectId: project.id,
          displayName: p.basename(path),
          uri: Uri.file(path).toString(),
          format: found.format,
          artifactKind: found.artifactKind,
          sizeBytes: found.sizeBytes,
          createdAt: now,
          availabilityStatus: 'available',
        ),
        ModelRecord(
          id: artifactId,
          projectId: project.id,
          artifactId: artifactId,
          name: found.modelName,
          framework: found.framework,
          frameworkVersion: found.frameworkVersion,
          supportLevel: found.supportLevel,
          warnings: [
            ...found.warnings,
            if (!inside &&
                found.warnings.any((w) => w.contains('external files')))
              'External data files were not copied into the project.',
          ],
          nodeCount: found.nodeCount,
          createdAt: now,
        ),
      );
      copied = null;
      _log.record('info', 'models', 'ARTIFACT_IMPORTED', p.basename(path));
      _byProject[project.id] = await _repository.list(project.id);
    });
    // Only a copy made here and never registered is removed.
    await copied?.delete();
    importing.remove(project.id);
    notifyListeners();
    return succeeded;
  }

  /// Copied models go to `artifacts/models`, weights to `artifacts/weights`.
  Future<File> _copyIntoProject(
    Project project,
    String source, {
    required bool weights,
  }) async {
    final directory = Directory(
      p.join(project.rootPath, 'artifacts', weights ? 'weights' : 'models'),
    );
    await directory.create(recursive: true);
    final stem = p.basenameWithoutExtension(source);
    final extension = p.extension(source);
    var target = File(p.join(directory.path, '$stem$extension'));
    for (var i = 1; await target.exists(); i++) {
      target = File(p.join(directory.path, '$stem-$i$extension'));
    }
    return File(source).copy(target.path);
  }

  /// What is wrong with [name] as the name of a model, or null.
  static String? nameProblem(String name) {
    final text = name.trim();
    if (text.isEmpty) return 'Give the model a name.';
    if (text.length > 120) return 'That name is too long.';
    if (RegExp(r'[\x00-\x1f]').hasMatch(text)) {
      return 'A name cannot contain control characters.';
    }
    return null;
  }

  /// Changes the name a model is shown under, here and in the explorer. The
  /// file keeps its name, wherever it is. Returns what is wrong with the name,
  /// or null when it worked.
  Future<String?> rename(
    String projectId,
    String artifactId,
    String name,
  ) async {
    final problem = nameProblem(name);
    if (problem != null) return problem;
    try {
      await _repository.rename(projectId, artifactId, name.trim());
      _byProject[projectId] = await _repository.list(projectId);
      _log.record('info', 'models', 'MODEL_RENAMED', name.trim());
      notifyListeners();
      return null;
    } on Object {
      return 'The model could not be renamed.';
    }
  }

  Future<bool> remove(String projectId, String artifactId) => _run(() async {
    await _repository.remove(projectId, artifactId);
    closeViewer(artifactId);
    _byProject[projectId] = await _repository.list(projectId);
  });

  /// Drops everything cached for a deleted project.
  void forget(String projectId) {
    for (final (artifact, _)
        in _byProject.remove(projectId) ?? const <ModelEntry>[]) {
      closeViewer(artifact.id);
    }
    notifyListeners();
  }

  ModelViewController? viewer(String artifactId) => _viewers[artifactId];

  /// Opens (or returns) the viewer of a model and starts loading its graph.
  /// The open viewer of a model, if its tab is open.
  ModelViewController? viewerOf(String artifactId) => _viewers[artifactId];

  /// Opens a model's viewer; [saved] is how it was left last time, kept only if the file is the same.
  ModelViewController open(Artifact artifact, {ModelViewSaved? saved}) {
    return _viewers[artifact.id] ??= () {
      final path = Uri.parse(artifact.uri).toFilePath();
      final viewer = ModelViewController(
        () => backend.getGraph(path),
        saved: saved != null && saved.signature == fileSignature(path)
            ? saved
            : null,
      );
      viewer.tensorSource = backend.tensors(path);
      viewer.addListener(notifyListeners);
      viewer.load();
      return viewer;
    }();
  }

  /// The tensor browser of an open weights-only model, kept while its tab is
  /// open so filters, selection and results survive switching tabs.
  TensorBrowserController? browser(String artifactId) {
    final viewer = _viewers[artifactId];
    final ir = viewer?.ir;
    if (viewer == null || ir == null) return null;
    final current = _browsers[artifactId];
    if (current != null && identical(current.ir, ir)) return current;
    current?.dispose();
    return _browsers[artifactId] = TensorBrowserController(
      ir,
      viewer.tensorSource!,
    );
  }

  void closeViewer(String artifactId) {
    _browsers.remove(artifactId)?.dispose();
    _viewers.remove(artifactId)?.dispose();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  Future<bool> _run(Future<void> Function() action) async {
    error = null;
    try {
      await action();
      notifyListeners();
      return true;
    } on AppError catch (failure) {
      error = failure;
    } on Exception catch (failure) {
      error = AppError(
        ErrorCode.internalError,
        'The model could not be saved or read.',
        component: 'models',
        details: '$failure',
      );
    }
    _logFailure(error!);
    notifyListeners();
    return false;
  }

  void _logFailure(AppError failure) => _log.record(
    'error',
    failure.component,
    failure.code.wireName,
    '${failure.diagnosticId} ${failure.details ?? failure.message}',
  );

  @override
  void dispose() {
    _workerChanges.cancel();
    for (final browser in _browsers.values) {
      browser.dispose();
    }
    for (final viewer in _viewers.values) {
      viewer.dispose();
    }
    super.dispose();
  }
}
