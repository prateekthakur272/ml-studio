import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import '../../core/log.dart';
import '../../core/persistence/file_repositories.dart' show newId;
import '../datasets/datasets_controller.dart';
import '../evaluations/evaluations_controller.dart';
import '../models/models_controller.dart';
import 'training_backend.dart';

const trainingTabPrefix = 'train:';

/// What the worker uses when a dataset has no train/validation split.
const defaultSplit = {'train': 0.8, 'val': 0.1, 'test': 0.1, 'seed': 0};

/// The architectures the worker can train, with a line about each.
const trainingArchitectures = <(String, String)>[
  ('simple_cnn', 'Small CNN: trains in seconds, for trying things out'),
  ('resnet18', 'ResNet-18: a solid default'),
  ('resnet34', 'ResNet-34'),
  ('resnet50', 'ResNet-50: larger and slower'),
  ('mobilenet_v3_small', 'MobileNetV3 small: light, for phones and CPUs'),
  ('mobilenet_v3_large', 'MobileNetV3 large'),
  ('efficientnet_b0', 'EfficientNet-B0'),
];

/// What the user chose in the new-training dialog.
class TrainingSettings {
  const TrainingSettings({
    required this.name,
    this.architecture = 'resnet18',
    this.epochs = 10,
    this.batchSize = 32,
    this.learningRate = 0.001,
    this.optimizer = 'adamw',
    this.imageSize = 224,
    this.device = 'auto',
    this.flip = true,
    this.colour = false,
    this.weightsPath,
    this.evaluateAfter = true,
  });

  final String name;
  final String architecture;
  final int epochs;
  final int batchSize;
  final double learningRate;
  final String optimizer;
  final int imageSize;

  /// `auto`, `cpu`, `mps` or `cuda`.
  final String device;
  final bool flip;
  final bool colour;

  /// A weights file to start from, instead of random weights.
  final String? weightsPath;

  /// Scores the new model on the validation split when training ends.
  final bool evaluateAfter;
}

/// What is known about a run that is going on now.
class LiveTraining {
  double progress = 0;
  final metrics = <Map<String, Object?>>[];
  final log = <String>[];
}

/// The training runs of each project.
class TrainingController extends ChangeNotifier {
  TrainingController(
    this._repository,
    this.backend,
    this.datasets,
    this.models,
    this.evaluations,
    this._log, {
    Future<String> Function(String path)? readFile,
  }) : _readFile = readFile ?? ((path) => File(path).readAsString());

  final TrainingRepository _repository;
  final TrainingBackend backend;
  final DatasetsController datasets;
  final ModelsController models;
  final EvaluationsController? evaluations;
  final LogStore _log;
  final Future<String> Function(String path) _readFile;

  final _byProject = <String, List<TrainingRun>>{};

  /// Runs going on now, by id.
  final live = <String, LiveTraining>{};

  List<TrainingRun>? runsOf(String projectId) => _byProject[projectId];

  TrainingRun? entry(String id) {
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
      if (stored[i].status == 'running' && !live.containsKey(stored[i].id)) {
        stored[i] = stored[i].finished('interrupted');
        await _repository.save(stored[i]);
      }
      // Runs saved by earlier versions name a folder that was never made.
      final run = stored[i];
      if (live.containsKey(run.id) ||
          !p.basename(run.runDir).startsWith('train-')) {
        continue;
      }
      try {
        final folder = await backend.folderOf(
          // Such a folder was named as `<project>/runs/train-<id>`.
          p.dirname(p.dirname(run.runDir)),
          run.id,
        );
        if (folder != null) {
          stored[i] = run.inFolder(folder);
          await _repository.save(stored[i]);
        }
      } on Object catch (failure) {
        _log.record('warn', 'training', 'RUN_FOLDER_UNKNOWN', '$failure');
      }
    }
    _byProject[projectId] = stored;
    notifyListeners();
  }

  /// The settings a run was started with, or null when they cannot be read.
  static TrainingSettings? settingsOf(TrainingRun run) {
    try {
      final c = jsonDecode(run.configJson) as Map<String, dynamic>;
      return TrainingSettings(
        name: '${c['name']}',
        architecture: '${c['architecture']}',
        epochs: (c['epochs'] as num).toInt(),
        batchSize: (c['batch_size'] as num).toInt(),
        learningRate: (c['lr'] as num).toDouble(),
        optimizer: '${c['optimizer']}',
        imageSize: (c['image_size'] as num).toInt(),
        device: '${c['device']}',
        flip: c['flip'] == true,
        colour: c['colour'] == true,
        weightsPath: c['weights'] as String?,
        evaluateAfter: c['evaluate_after'] != false,
      );
    } on Object {
      return null;
    }
  }

  /// Whether [resume] can continue this run: it stopped, and its settings and
  /// dataset are still there.
  bool canResume(TrainingRun run) =>
      run.resumable &&
      backend.ready &&
      settingsOf(run) != null &&
      _datasetOf(run) != null;

  Dataset? _datasetOf(TrainingRun run) => datasets
      .datasetsOf(run.projectId)
      ?.where((d) => d.id == run.datasetId)
      .firstOrNull;

  /// Continues a stopped run from its last checkpoint.
  Future<void> resume(Project project, TrainingRun run) async {
    final settings = settingsOf(run);
    final dataset = _datasetOf(run);
    if (settings == null || dataset == null) return;
    await start(project, dataset: dataset, settings: settings, resume: run);
  }

  /// The configuration sent to the worker.
  Map<String, Object?> configurationOf(
    Project project,
    Dataset dataset,
    TrainingSettings s,
    String runDir, {
    bool resume = false,
  }) => {
    'project': project.rootPath,
    'dataset': dataset.path,
    'dataset_options': optionsOf(dataset),
    'run_dir': runDir,
    'output_dir': p.join(project.rootPath, 'models'),
    'name': s.name,
    'model': s.architecture,
    'epochs': s.epochs,
    'batch_size': s.batchSize,
    'lr': s.learningRate,
    'optimizer': s.optimizer,
    'image_size': s.imageSize,
    'device': s.device,
    'augment': {'flip': s.flip, 'color': s.colour},
    'weights': ?s.weightsPath,
    if (resume) 'resume': true,
  };

  /// Trains to the end, saving the run as it starts and as it ends. When
  /// [resume] is given, continues that run from its last checkpoint.
  Future<void> start(
    Project project, {
    required Dataset dataset,
    required TrainingSettings settings,
    TrainingRun? resume,
  }) async {
    final id = resume?.id ?? newId();
    final runDir =
        resume?.runDir ?? p.join(project.rootPath, 'runs', 'train-$id');
    var run = TrainingRun(
      id: id,
      projectId: project.id,
      name: settings.name,
      architecture: settings.architecture,
      datasetId: dataset.id,
      datasetName: dataset.name,
      status: 'running',
      runDir: runDir,
      configJson: jsonEncode({
        'name': settings.name,
        'architecture': settings.architecture,
        'epochs': settings.epochs,
        'batch_size': settings.batchSize,
        'lr': settings.learningRate,
        'optimizer': settings.optimizer,
        'image_size': settings.imageSize,
        'device': settings.device,
        'flip': settings.flip,
        'colour': settings.colour,
        'weights': settings.weightsPath,
        'evaluate_after': settings.evaluateAfter,
      }),
      epochs: settings.epochs,
      createdAt: resume?.createdAt ?? DateTime.now().toUtc(),
    );
    final state = live[id] = LiveTraining();
    if (resume != null) state.metrics.addAll(await metricsOf(resume));
    await _save(run);
    // A resumed run is a new task on the same folder.
    final taskId = resume == null
        ? id
        : '$id-${DateTime.now().microsecondsSinceEpoch}';
    _tasks[id] = taskId;
    Map<String, Object?>? details;
    String? output;
    try {
      await for (final update in backend.run(
        taskId,
        configurationOf(
          project,
          dataset,
          settings,
          runDir,
          resume: resume != null,
        )..addAll({if (resume != null) 'appTask': id}),
      )) {
        if (update.progress case final value?) state.progress = value;
        if (update.metrics case final row?) state.metrics.add(row);
        if (update.log case final line?) state.log.add(line);
        if (update.runDir case final folder?) {
          run = run.inFolder(folder);
          await _save(run);
        }
        if (update.progress != null ||
            update.metrics != null ||
            update.log != null) {
          notifyListeners();
        }
        switch (update.status) {
          case TaskStatus.completed:
            details = update.details;
            output = update.output;
          case TaskStatus.failed:
            run = run.finished('failed', error: update.error);
          case TaskStatus.cancelled:
            run = run.finished('cancelled');
          default:
        }
      }
      if (output != null && run.status == 'running') {
        run = await _finish(project, dataset, settings, run, output, details);
      } else if (run.status == 'running') {
        run = run.finished('interrupted', error: 'The worker stopped.');
      }
    } on Object catch (failure) {
      final message = failure is AppError ? failure.message : '$failure';
      run = run.finished('failed', error: message);
    }
    live.remove(id);
    _tasks.remove(id);
    _log.record(
      run.status == 'failed' ? 'error' : 'info',
      'training',
      'TRAINING_${run.status.toUpperCase()}',
      run.error ?? run.name,
      taskId: id,
    );
    await _save(run);
  }

  final _tasks = <String, String>{};

  /// Adds the trained model to the project and, if asked, scores it.
  Future<TrainingRun> _finish(
    Project project,
    Dataset dataset,
    TrainingSettings settings,
    TrainingRun run,
    String output,
    Map<String, Object?>? details,
  ) async {
    final done = run.finished(
      'completed',
      bestEpoch: (details?['best_epoch'] as num?)?.toInt(),
      bestValAcc: (details?['best_val_acc'] as num?)?.toDouble(),
      modelName: p.basename(output),
    );
    final added = await models.import(project, output);
    if (!added) {
      return done.finished(
        'completed',
        error: 'The trained model could not be added to the project.',
      );
    }
    if (settings.evaluateAfter && evaluations != null) {
      final uri = Uri.file(output).toString();
      for (final (artifact, _)
          in models.modelsOf(project.id) ?? const <ModelEntry>[]) {
        if (artifact.uri == uri) {
          // Not awaited: the run is complete, scoring continues on its own.
          unawaited(
            evaluations!.start(
              project,
              dataset: dataset,
              model: artifact,
              split: 'val',
              options: const {},
              // Training used the default split; score the same images.
              optionsOverride: details?['split_fallback'] == true
                  ? jsonEncode({'split': defaultSplit})
                  : null,
            ),
          );
          break;
        }
      }
    }
    return done;
  }

  /// The per-epoch numbers: what has arrived, or the run's file.
  Future<List<Map<String, Object?>>> metricsOf(TrainingRun run) async {
    final state = live[run.id];
    if (state != null) return state.metrics;
    final file = p.join(run.runDir, 'metrics.jsonl');
    try {
      return [
        for (final line in const LineSplitter().convert(await _readFile(file)))
          if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> cancel(String runId) async {
    final task = _tasks[runId];
    if (task == null) return;
    try {
      await backend.cancel(task);
    } on AppError catch (failure) {
      _log.record('error', 'training', failure.code.wireName, runId);
    }
  }

  /// Removes the run and its folder (checkpoints, logs).
  Future<void> remove(Project project, TrainingRun run) async {
    try {
      await backend.discard(project.rootPath, run.id);
    } on Object catch (failure) {
      _log.record('error', 'training', 'RUN_NOT_DELETED', '$failure');
    }
    await _repository.remove(run.projectId, run.id);
    final folder = Directory(run.runDir);
    if (p.basename(run.runDir).startsWith('train-') && folder.existsSync()) {
      folder.deleteSync(recursive: true);
    }
    _byProject[run.projectId] = await _repository.list(run.projectId);
    notifyListeners();
  }

  void forget(String projectId) {
    _byProject.remove(projectId);
    notifyListeners();
  }

  Future<void> _save(TrainingRun run) async {
    await _repository.save(run);
    _byProject[run.projectId] = await _repository.list(run.projectId);
    notifyListeners();
  }
}
