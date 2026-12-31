import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../core/log.dart';
import 'batch_controller.dart';
import '../../core/persistence/workspace_state.dart';
import '../media/media_models.dart';
import 'benchmark_controller.dart';
import 'compare_controller.dart';
import 'playground_backend.dart';
import 'detection_settings.dart';
import 'playground_files.dart';
import 'settings_store.dart';
import 'playground_options.dart';

/// Tab ids of playgrounds are this prefix plus the artifact id.
const playgroundTabPrefix = 'play:';
const benchmarkTabPrefix = 'bench:';
const compareModelsTabPrefix = 'diff:';

/// One finished (or failed) run, kept in the history strip.
class RunRecord {
  RunRecord({
    required this.id,
    required this.time,
    required this.mode,
    required this.provider,
    this.result,
    this.error,
  });

  final int id;
  final DateTime time;
  final PlaygroundMode mode;
  final String provider;
  final InferenceResult? result;
  final AppError? error;

  bool get ok => result != null;
  double? get totalMs => result?.timings.total;

  /// The top prediction in words, if the run had one.
  String? get headline {
    final top = result?.predictions.firstOrNull?.topK.firstOrNull;
    if (top == null) return null;
    final name = top.label ?? 'class ${top.index}';
    return '$name ${(top.score * 100).toStringAsFixed(1)}%';
  }
}

enum CameraStatus { idle, streaming }

/// The latest camera frame and live numbers. Changes at frame rate, so it has
/// its own notifier and does not rebuild the whole view.
@immutable
class CameraLive {
  const CameraLive({
    this.jpeg,
    this.predictions = const [],
    this.latencyMs,
    this.timings,
    this.fps,
    this.frameError,
    this.frames = 0,
  });

  final Uint8List? jpeg;
  final List<Prediction> predictions;
  final double? latencyMs;

  /// Where the latest frame's time went.
  final Timings? timings;
  final double? fps;

  /// The worker's reason the latest frame failed; the stream continues.
  final String? frameError;
  final int frames;
}

/// State of one open playground tab.
class PlaygroundController extends ChangeNotifier {
  PlaygroundController({
    required this.backend,
    required this.modelPath,
    required this.modelName,
    this.log,
    this.settings,
    this.settingsKey = '',
    this.maxHistory = 20,
    this.readBytes = readBoundedInBackground,
    this.readLabels = readLabelsInBackground,
    this.siblingModels = _noSiblings,
    this.listPictures = listPicturesInBackground,
    PlaygroundSaved? saved,
  }) {
    _saved = saved;
  }

  final PlaygroundBackend backend;
  final String modelPath;
  final String modelName;
  final LogStore? log;

  /// Where the detection settings are kept between sessions, and under which
  /// name; null keeps them only while the tab is open.
  final PlaygroundSettingsStore? settings;
  final String settingsKey;
  final int maxHistory;
  final BoundedReader readBytes;
  final LabelsReader readLabels;

  /// The project's other models that can take part in a comparison.
  final List<SiblingModel> Function() siblingModels;
  final PictureLister listPictures;

  static List<SiblingModel> _noSiblings() => const [];

  bool _disposed = false;

  /// How the playground was left last time; used once, when the model has been described.
  PlaygroundSaved? _saved;

  /// What is kept of the model's input between visits: the input kind and the provider (shared by its panels).
  PlaygroundSaved snapshot() => PlaygroundSaved(
    // The camera is never come back to: it must be started on purpose.
    mode: mode == PlaygroundMode.camera ? null : mode.name,
    provider: signature == null ? null : provider,
  );

  /// Times the current input; lives as long as the tab.
  late final BenchmarkController benchmark = BenchmarkController(this);

  /// Runs the current input on two models or providers and diffs the outputs.
  late final CompareController compare = CompareController(this);

  /// Runs a folder of pictures through the model and scores them.
  late final BatchController batch = BatchController(this);

  // Signature.
  bool loading = false;
  ModelSignature? signature;
  AppError? loadError;

  // Mode and options.
  PlaygroundMode mode = PlaygroundMode.tensors;
  String provider = '';
  int topK = 5;
  final ImageOptions imageOptions = ImageOptions();

  /// How boxes are chosen and drawn; applied here, so changes show at once.
  final DetectionSettings detection = DetectionSettings();
  final TextOptions textOptions = TextOptions();
  TensorOptions? tensorOptions;

  // The chosen picture.
  String? imageName;
  Uint8List? imageBytes;

  /// The image each result came from, so boxes stay on the right picture.
  final _resultImages = Expando<Uint8List>();
  Uint8List? imageFor(InferenceResult result) => _resultImages[result];
  String? imageProblem;
  bool imageLoading = false;
  int _imageToken = 0;

  String? labelsProblem;

  // Running.
  bool running = false;
  AppError? error;

  /// A plain sentence about the last action (for example, a cancelled run).
  String? notice;
  InferenceResult? result;
  PlaygroundMode? resultMode;
  int _generation = 0;
  Completer<void>? _cancel;
  int _nextRunId = 1;
  final List<RunRecord> history = [];
  int? shownRunId;

  // Camera.
  CameraList? cameras;
  bool listingCameras = false;
  AppError? cameraError;
  int? selectedCamera;
  String maxFps = '${PlaygroundLimits.defaultFps.toInt()}';
  CameraStatus cameraStatus = CameraStatus.idle;
  final ValueNotifier<CameraLive> live = ValueNotifier(const CameraLive());
  StreamSubscription<CameraFrameResult>? _cameraSub;
  final List<int> _frameTimes = [];

  // Loading the signature.

  Future<void> load() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      final loaded = await backend.describe(modelPath);
      if (_disposed) return;
      final kept = settings?.load(settingsKey);
      if (kept != null) {
        detection.apply(kept);
        _savedDetection = jsonEncode(detection.toJson());
      }
      signature = loaded;
      if (loaded.normalises || loaded.fixedInput) {
        imageOptions.startFrom(loaded);
      }
      tensorOptions = TensorOptions(loaded.inputs);
      provider = loaded.providers.contains('CPUExecutionProvider')
          ? 'CPUExecutionProvider'
          : (loaded.providers.firstOrNull ?? '');
      final spec = loaded.image;
      if (spec != null && spec.channels == 1) imageOptions.grayscale = true;
      final text = loaded.text;
      if (text?.maxLength != null) {
        textOptions.maxLength = '${text!.maxLength}';
      }
      final suggested = PlaygroundMode.fromWire(loaded.suggestedMode);
      mode = unavailableReason(suggested) == null
          ? suggested
          // Never fall back to the camera: it must be chosen on purpose.
          : [
              PlaygroundMode.tensors,
              PlaygroundMode.text,
              PlaygroundMode.image,
            ].firstWhere(
              (m) => unavailableReason(m) == null,
              orElse: () => PlaygroundMode.tensors,
            );
      _applySaved();
    } on Object catch (failure) {
      if (_disposed) return;
      loadError = _asError(failure, 'The model could not be described.');
      _record(loadError!);
    }
    loading = false;
    _notify();
    if (loadError == null && mode == PlaygroundMode.camera) {
      unawaited(loadCameras());
    }
  }

  /// Puts the input kind and provider of an earlier visit back, when this model can still do them.
  void _applySaved() {
    final saved = _saved;
    _saved = null;
    if (saved == null) return;
    final wanted = PlaygroundMode.values.asNameMap()[saved.mode];
    if (wanted != null &&
        wanted != PlaygroundMode.camera &&
        unavailableReason(wanted) == null) {
      mode = wanted;
    }
    final names = signature?.providers ?? const <String>[];
    if (saved.provider != null && names.contains(saved.provider)) {
      provider = saved.provider!;
    }
  }

  // Modes.

  /// Why [m] cannot be used, in plain words; null when it can.
  String? unavailableReason(PlaygroundMode m) {
    final s = signature;
    if (s == null) return 'The model has not been described yet.';
    switch (m) {
      case PlaygroundMode.image:
        if (!s.capabilities.image) {
          return 'The worker cannot decode images. Install Pillow in the '
              'worker environment.';
        }
        if (s.image == null) {
          return 'This model has no image input (a float or uint8 tensor of '
              'rank 4 with 1 or 3 channels).';
        }
      case PlaygroundMode.camera:
        if (!s.capabilities.camera) {
          return 'The worker cannot use cameras. Install OpenCV in the '
              'worker environment.';
        }
        if (s.image == null) {
          return 'This model has no image input, so a camera cannot feed it.';
        }
      case PlaygroundMode.text:
        if (!s.capabilities.text) {
          return 'The worker cannot tokenize text. Install tokenizers in the '
              'worker environment.';
        }
        if (s.text == null) {
          return 'This model has no token-id input such as input_ids.';
        }
      case PlaygroundMode.tensors:
        if (!s.capabilities.tensors) {
          return 'The worker cannot run models. Install onnxruntime and '
              'numpy in the worker environment.';
        }
    }
    return null;
  }

  void setMode(PlaygroundMode next) {
    if (next == mode || unavailableReason(next) != null) return;
    // Leaving the camera releases it: nothing keeps recording unseen.
    if (cameraStatus == CameraStatus.streaming) unawaited(stopCamera());
    mode = next;
    notice = null;
    _notify();
    if (next == PlaygroundMode.camera && cameras == null && !listingCameras) {
      unawaited(loadCameras());
    }
  }

  String? _savedDetection;

  void _keepSettings() {
    final store = settings;
    if (store == null || settingsKey.isEmpty) return;
    final json = detection.toJson();
    final text = jsonEncode(json);
    if (text == _savedDetection) return;
    _savedDetection = text;
    store.save(settingsKey, json);
  }

  /// Applies an edit to an option and rebuilds listeners.
  void edit(VoidCallback change) {
    change();
    _keepSettings();
    _notify();
  }

  void setProvider(String value) => edit(() => provider = value);

  void setTopK(int value) =>
      edit(() => topK = value.clamp(1, PlaygroundLimits.maxTopK));

  // Files.

  Future<void> loadImage(String path) async {
    final token = ++_imageToken;
    imageLoading = true;
    imageProblem = null;
    _notify();
    try {
      final bytes = await readBytes(path, PlaygroundLimits.maxImageBytes);
      if (_disposed || token != _imageToken) return;
      imageBytes = bytes;
      imageName = _basename(path);
    } on Object catch (failure) {
      if (_disposed || token != _imageToken) return;
      imageProblem = _asError(failure, 'The image could not be read.').message;
    }
    imageLoading = false;
    _notify();
  }

  void clearImage() {
    _imageToken++;
    edit(() {
      imageBytes = null;
      imageName = null;
      imageProblem = null;
      imageLoading = false;
    });
  }

  /// Loads a labels file into the options of [forMode] (image or text).
  Future<void> loadLabels(String path, PlaygroundMode forMode) async {
    labelsProblem = null;
    try {
      final labels = await readLabels(path);
      if (_disposed) return;
      final choice = LabelsChoice(_basename(path), labels);
      if (forMode == PlaygroundMode.text) {
        textOptions.labels = choice;
      } else {
        imageOptions.labels = choice;
      }
    } on Object catch (failure) {
      if (_disposed) return;
      labelsProblem = _asError(
        failure,
        'The labels could not be read.',
      ).message;
    }
    _notify();
  }

  void clearLabels(PlaygroundMode forMode) => edit(() {
    labelsProblem = null;
    if (forMode == PlaygroundMode.text) {
      textOptions.labels = null;
    } else {
      imageOptions.labels = null;
    }
  });

  // Running.

  /// Why Run is unavailable right now; null when it can run.
  String? get runBlocker {
    final s = signature;
    if (s == null) return 'The model is not loaded.';
    final reason = unavailableReason(mode);
    if (reason != null) return reason;
    switch (mode) {
      case PlaygroundMode.image:
        if (imageLoading) return 'Reading the image…';
        if (imageBytes == null) return 'Choose an image first.';
        return imageOptions.validate(s.image!);
      case PlaygroundMode.camera:
        return cameraBlocker;
      case PlaygroundMode.text:
        return textOptions.validate(s.text!);
      case PlaygroundMode.tensors:
        return tensorOptions?.validate();
    }
  }

  Map<String, Object?> _otherInputs(Set<String?> covered) => {
    for (final input in signature!.inputs)
      if (!covered.contains(input.name)) input.name: {'fill': 'zeros'},
  };

  /// Inputs of the model that the image options do not feed.
  List<String> get imageExtraInputs => [
    for (final i in signature?.inputs ?? const <TensorSpec>[])
      if (i.name != signature?.image?.input) i.name,
  ];

  Map<String, Object?> _imageJson() {
    final spec = signature!.image!;
    final json = imageOptions.toJson(
      spec,
      topK: topK,
      otherInputs: _otherInputs({spec.input}),
    );
    // Ask for every candidate; the threshold and overlap limit are applied
    // in the app (see [detection]).
    json['detection'] = {
      ...?(json['detection'] as Map<String, Object?>?),
      'raw': true,
      'confidence': DetectionSettings.floor,
    };
    return json;
  }

  /// Whether detection settings mean something now: a detector has answered,
  /// or the user chose to read the outputs as detection.
  bool get hasDetections =>
      imageOptions.output == OutputKind.detection ||
      (signature?.detector ?? false) ||
      (result?.predictions.any((p) => p.isDetection) ?? false) ||
      live.value.predictions.any((p) => p.isDetection);

  /// The classes that can be chosen: the model's own names, or the ones seen.
  List<(int, String)> get classChoices {
    final names = signature?.classNames ?? const <String>[];
    if (names.isNotEmpty) return [for (final (i, n) in names.indexed) (i, n)];
    final seen = <int, String>{};
    for (final p in [...?result?.predictions, ...live.value.predictions]) {
      for (final box in p.boxes) {
        seen[box.index] = box.label;
      }
    }
    return [for (final e in seen.entries) (e.key, e.value)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
  }

  Map<String, Object?> _textJson() {
    final spec = signature!.text!;
    return textOptions.toJson(
      spec,
      topK: topK,
      otherInputs: _otherInputs({
        spec.inputIds,
        spec.attentionMask,
        spec.tokenTypeIds,
      }),
    );
  }

  /// The options JSON sent for the current mode (for tests and diagnostics).
  Map<String, Object?> buildOptions() => switch (mode) {
    PlaygroundMode.image || PlaygroundMode.camera => _imageJson(),
    PlaygroundMode.text => _textJson(),
    PlaygroundMode.tensors => tensorOptions!.toJson(topK: topK),
  };

  Future<void> run() async {
    if (running || mode == PlaygroundMode.camera || runBlocker != null) return;
    final generation = ++_generation;
    final cancel = _cancel = Completer<void>();
    final started = mode;
    final fed = started == PlaygroundMode.image ? imageBytes : null;
    running = true;
    error = null;
    notice = null;
    _notify();
    try {
      final options = buildOptions();
      final outcome = await backend.run(
        modelPath,
        started.wire,
        options,
        image: fed,
        provider: provider,
        cancelWhen: cancel.future,
      );
      if (_disposed || generation != _generation) return;
      if (fed != null) _resultImages[outcome] = fed;
      result = outcome;
      resultMode = started;
      final record = _addRecord(started, result: outcome);
      shownRunId = record.id;
    } on Object catch (failure) {
      if (_disposed || generation != _generation) return;
      final failed = _asError(failure, 'The run failed.');
      error = failed;
      _record(failed);
      shownRunId = _addRecord(started, error: failed).id;
    }
    running = false;
    _cancel = null;
    _notify();
  }

  /// Stops waiting. An answer that arrives later is discarded.
  void cancel() {
    if (!running) return;
    _generation++;
    _cancel?.complete();
    _cancel = null;
    running = false;
    notice = 'The run was cancelled.';
    _notify();
  }

  RunRecord _addRecord(
    PlaygroundMode m, {
    InferenceResult? result,
    AppError? error,
  }) {
    final record = RunRecord(
      id: _nextRunId++,
      time: DateTime.now(),
      mode: m,
      provider: result?.provider.isNotEmpty == true
          ? result!.provider
          : provider,
      result: result,
      error: error,
    );
    history.insert(0, record);
    if (history.length > maxHistory) {
      history.removeRange(maxHistory, history.length);
    }
    return record;
  }

  /// Shows an earlier run in the results panel.
  void showRun(RunRecord record) {
    if (running) return;
    result = record.result;
    resultMode = record.mode;
    error = record.error;
    shownRunId = record.id;
    notice = null;
    _notify();
  }

  void clearHistory() {
    history.clear();
    shownRunId = null;
    _notify();
  }

  // Camera.

  String? get cameraBlocker {
    final s = signature;
    if (s?.image == null) return 'This model has no image input.';
    if (listingCameras) return 'Looking for cameras…';
    final list = cameras;
    if (list == null) return 'Cameras have not been listed yet.';
    if (list.problem.isNotEmpty || list.cameras.isEmpty) {
      return list.problem.isNotEmpty ? list.problem : 'No camera was found.';
    }
    if (selectedCamera == null) return 'Choose a camera.';
    final fps = double.tryParse(maxFps.trim());
    if (fps == null || fps < 1 || fps > PlaygroundLimits.maxFps) {
      return 'Frame rate must be between 1 and 30.';
    }
    return imageOptions.validate(s!.image!);
  }

  Future<void> loadCameras() async {
    if (listingCameras) return;
    listingCameras = true;
    cameraError = null;
    _notify();
    try {
      final found = await backend.listCameras();
      if (_disposed) return;
      cameras = found;
      final stillThere = found.cameras.any((c) => c.index == selectedCamera);
      if (!stillThere) selectedCamera = found.cameras.firstOrNull?.index;
    } on Object catch (failure) {
      if (_disposed) return;
      cameraError = _asError(failure, 'The cameras could not be listed.');
      _record(cameraError!);
      cameras = null;
    }
    listingCameras = false;
    _notify();
  }

  void selectCamera(int index) => edit(() => selectedCamera = index);

  /// Starts live inference. Only ever called from an explicit click.
  void startCamera() {
    if (cameraStatus == CameraStatus.streaming || cameraBlocker != null) {
      return;
    }
    cameraError = null;
    _frameTimes.clear();
    live.value = const CameraLive();
    cameraStatus = CameraStatus.streaming;
    final stream = backend.streamCamera(
      modelPath,
      selectedCamera!,
      _imageJson(),
      provider: provider,
      maxFps: double.parse(maxFps.trim()),
    );
    _cameraSub = stream.listen(
      _onFrame,
      onError: (Object failure) {
        _endCamera();
        cameraError = _asError(failure, 'The camera stream stopped.');
        _record(cameraError!);
        _notify();
      },
      onDone: () {
        if (cameraStatus != CameraStatus.streaming) return;
        _endCamera();
        cameraError = AppError(
          ErrorCode.workerDisconnected,
          'The camera stream ended unexpectedly.',
          component: 'playground',
          recoverable: true,
        );
        _notify();
      },
      cancelOnError: true,
    );
    _notify();
  }

  void _onFrame(CameraFrameResult frame) {
    if (_disposed || cameraStatus != CameraStatus.streaming) return;
    final before = live.value;
    if (frame.error != null) {
      live.value = CameraLive(
        jpeg: before.jpeg,
        predictions: before.predictions,
        latencyMs: before.latencyMs,
        timings: before.timings,
        fps: before.fps,
        frameError: frame.error,
        frames: before.frames,
      );
      return;
    }
    _frameTimes.add(frame.timestampMs);
    if (_frameTimes.length > 10) _frameTimes.removeAt(0);
    double? fps;
    if (_frameTimes.length >= 2) {
      final span = _frameTimes.last - _frameTimes.first;
      if (span > 0) fps = (_frameTimes.length - 1) * 1000 / span;
    }
    live.value = CameraLive(
      jpeg: frame.hasImage ? frame.jpeg : before.jpeg,
      predictions: frame.predictions,
      latencyMs: frame.timings.total,
      timings: frame.timings,
      fps: fps,
      frames: before.frames + 1,
    );
  }

  void _endCamera() {
    final sub = _cameraSub;
    _cameraSub = null;
    cameraStatus = CameraStatus.idle;
    if (sub != null) unawaited(sub.cancel());
  }

  /// Cancels the stream, which tells the worker to release the camera.
  Future<void> stopCamera() async {
    final sub = _cameraSub;
    if (cameraStatus != CameraStatus.streaming && sub == null) return;
    _cameraSub = null;
    cameraStatus = CameraStatus.idle;
    _notify();
    await sub?.cancel();
  }

  // Helpers.

  AppError _asError(Object failure, String fallback) => failure is AppError
      ? failure
      : AppError(
          ErrorCode.internalError,
          fallback,
          component: 'playground',
          details: failure.runtimeType.toString(),
          recoverable: true,
        );

  /// The input picture of [result], with what the model found over it, for the viewer; null when there was no picture.
  MediaPicture? viewerSet(InferenceResult result) {
    final bytes = imageFor(result);
    if (bytes == null) return null;
    final boxes = [
      for (final prediction in result.predictions)
        if (prediction.isDetection) ...detection.shown(prediction).boxes,
    ];
    final top = [
      for (final prediction in result.predictions)
        if (!prediction.isDetection) ...prediction.topK.take(1),
    ].firstOrNull;
    return MediaPicture(
      key: 'play:$modelPath#${identityHashCode(result)}',
      title: imageName ?? 'Input picture',
      subtitle: modelName,
      load: () async => MediaImage(
        bytes: bytes,
        boxes: boxes,
        label: top == null
            ? null
            : '${top.label ?? 'class ${top.index}'} '
                  '${(top.score * 100).toStringAsFixed(1)}%',
        info: {
          'Model': modelName,
          if (result.provider.isNotEmpty) 'Provider': result.provider,
        },
      ),
    );
  }

  /// For the tools built on the playground's input (benchmark, compare, …):
  /// a failure as an [AppError], logged.
  AppError failureOf(Object failure, String fallback) {
    final e = _asError(failure, fallback);
    _record(e);
    return e;
  }

  bool get disposed => _disposed;

  /// Logs the diagnostic id and the code, never image or tensor contents.
  void _record(AppError e) => log?.record(
    'error',
    'playground',
    e.code.wireName,
    '${e.diagnosticId} ${e.message}',
  );

  static String _basename(String path) =>
      path.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).lastOrNull ??
      path;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _cancel?.complete();
    _cameraSub?.cancel();
    _cameraSub = null;
    live.dispose();
    benchmark.dispose();
    compare.dispose();
    batch.dispose();
    super.dispose();
  }
}
