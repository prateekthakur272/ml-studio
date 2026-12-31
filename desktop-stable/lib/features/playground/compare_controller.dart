import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'compare_logic.dart';
import 'playground_controller.dart';
import 'playground_options.dart';

/// A model of the project that run B can use.
typedef SiblingModel = ({String name, String path});

/// Runs the playground's current input on two things (a model on a provider
/// against another model, or the same model on another provider) and compares
/// every output tensor.
class CompareController extends ChangeNotifier {
  CompareController(this.owner);

  final PlaygroundController owner;

  /// Run A's provider; empty means the playground's own choice.
  String providerA = '';

  /// The other model, or null for the same model.
  String? otherPath;
  String providerB = '';

  ModelSignature? otherSignature;
  bool describing = false;
  String? otherProblem;

  String rtol = '0.001';
  String atol = '0.00001';

  bool running = false;
  AppError? errorA;
  AppError? errorB;
  InferenceResult? resultA;
  InferenceResult? resultB;
  Comparison? comparison;
  String? namesNote;

  Completer<void>? _cancel;
  int _generation = 0;
  bool _disposed = false;

  String get pathB => otherPath ?? owner.modelPath;

  String get nameB {
    final other = otherPath;
    if (other == null) return owner.modelName;
    return owner
            .siblingModels()
            .where((m) => m.path == other)
            .firstOrNull
            ?.name ??
        other.split(RegExp(r'[\\/]')).last;
  }

  List<String> get providersA => owner.signature?.providers ?? const [];
  List<String> get providersB =>
      (otherPath == null ? owner.signature : otherSignature)?.providers ??
      const [];

  String get effectiveA => providerA.isEmpty ? owner.provider : providerA;
  String get effectiveB {
    if (providerB.isNotEmpty && providersB.contains(providerB)) {
      return providerB;
    }
    if (providersB.contains(effectiveA)) return effectiveA;
    return providersB.firstOrNull ?? '';
  }

  void edit(VoidCallback change) {
    change();
    _notify();
  }

  void setProviderA(String value) => edit(() => providerA = value);
  void setProviderB(String value) => edit(() => providerB = value);

  /// Chooses run B's model (null: the same model) and reads its signature, so
  /// its providers can be offered.
  Future<void> chooseOther(String? path) async {
    if (running) return;
    otherPath = path;
    otherSignature = null;
    otherProblem = null;
    providerB = '';
    if (path == null) {
      _notify();
      return;
    }
    describing = true;
    _notify();
    try {
      final signature = await owner.backend.describe(path);
      if (_disposed || otherPath != path) return;
      otherSignature = signature;
    } on Object catch (failure) {
      if (_disposed || otherPath != path) return;
      otherProblem = owner
          .failureOf(failure, 'The model could not be opened.')
          .message;
    }
    describing = false;
    _notify();
  }

  double? _tolerance(String text) {
    final n = double.tryParse(text.trim());
    return n == null || n < 0 ? null : n;
  }

  /// Why a comparison cannot start; null when it can.
  String? get blocker {
    if (owner.mode == PlaygroundMode.camera) {
      return 'A camera stream cannot be compared. Choose Vision, Text or '
          'Tensors.';
    }
    final fromInput = owner.runBlocker;
    if (fromInput != null) return fromInput;
    if (describing) return 'Reading the other model…';
    if (otherProblem != null) return otherProblem;
    if (otherPath != null && otherSignature == null) {
      return 'The other model has not been read.';
    }
    if (otherPath == null && effectiveA == effectiveB) {
      return 'Run A and run B are the same model on the same provider. '
          'Choose another provider or model for B.';
    }
    if (_tolerance(rtol) == null || _tolerance(atol) == null) {
      return 'Tolerance: numbers of 0 or more.';
    }
    return null;
  }

  /// Run A's options, with its input's name changed to the other model's when
  /// each has one input and only the names differ (exporters name them freely).
  Map<String, Object?> _forOtherModel(Map<String, Object?> options) {
    final mine = owner.signature?.inputs;
    final theirs = otherSignature?.inputs;
    if (otherPath == null || mine?.length != 1 || theirs?.length != 1) {
      return options;
    }
    final from = mine!.single.name, to = theirs!.single.name;
    if (from == to) return options;
    Map<String, Object?> renamed(Object? specs) => {
      for (final e in (specs! as Map).entries)
        e.key == from ? to : '${e.key}': e.value,
    };
    return {
      ...options,
      if (options['input'] == from) 'input': to,
      if (options['inputs'] != null) 'inputs': renamed(options['inputs']),
    };
  }

  Future<void> start() async {
    if (running || blocker != null) return;
    final generation = ++_generation;
    final cancel = _cancel = Completer<void>();
    final mode = owner.mode;
    final image = mode == PlaygroundMode.image ? owner.imageBytes : null;
    final options = {...owner.buildOptions(), 'raw_outputs': true};
    running = true;
    errorA = errorB = null;
    resultA = resultB = null;
    comparison = null;
    _notify();
    try {
      // One after the other, so that each run's timing is its own.
      final answer = await owner.backend.run(
        owner.modelPath,
        mode.wire,
        options,
        image: image,
        provider: effectiveA,
        cancelWhen: cancel.future,
      );
      if (_disposed || generation != _generation) return;
      resultA = answer;
    } on Object catch (failure) {
      if (_disposed || generation != _generation) return;
      errorA = owner.failureOf(failure, 'Run A failed.');
    }
    if (generation != _generation || _disposed) return;
    if (errorA == null) {
      try {
        final answer = await owner.backend.run(
          pathB,
          mode.wire,
          _forOtherModel(options),
          image: image,
          provider: effectiveB,
          cancelWhen: cancel.future,
        );
        if (_disposed || generation != _generation) return;
        resultB = answer;
      } on Object catch (failure) {
        if (_disposed || generation != _generation) return;
        errorB = owner.failureOf(failure, 'Run B failed.');
      }
    }
    if (generation != _generation || _disposed) return;
    final a = resultA, b = resultB;
    if (a != null && b != null) {
      comparison = compareRuns(
        a,
        b,
        tolerance: Tolerance(
          rtol: _tolerance(rtol) ?? 1e-3,
          atol: _tolerance(atol) ?? 1e-5,
        ),
      );
    }
    running = false;
    _cancel = null;
    _notify();
  }

  /// Stops waiting; an answer that arrives later is discarded.
  void cancel() {
    if (!running) return;
    _generation++;
    _cancel?.complete();
    _cancel = null;
    running = false;
    _notify();
  }

  void clear() {
    if (running) return;
    resultA = resultB = null;
    errorA = errorB = null;
    comparison = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _cancel?.complete();
    super.dispose();
  }
}
