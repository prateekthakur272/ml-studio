import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'playground_controller.dart';
import 'playground_options.dart';

/// What one execution provider's benchmark is doing or found.
class BenchmarkRun {
  BenchmarkRun(this.provider);

  /// The provider that did the work: not the one asked for when that one could
  /// not start.
  String get ranOn =>
      (summary?.provider ?? '').isEmpty ? provider : summary!.provider;

  bool get fellBack => provider.isNotEmpty && ranOn != provider;

  final String provider;
  BenchmarkPhase phase = BenchmarkPhase.cold;
  int done = 0;
  int total = 1;

  /// Wall time of every counted run so far, for the live chart.
  final List<double> live = [];
  BenchmarkSummary? summary;
  AppError? error;
  bool cancelled = false;

  bool get finished => summary != null || error != null || cancelled;
}

/// Times the playground's current input again and again, on one or more
/// execution providers, and keeps the numbers of the last session.
class BenchmarkController extends ChangeNotifier {
  BenchmarkController(this.owner);

  final PlaygroundController owner;

  static const maxWarmup = 200;
  static const maxIterations = 5000;

  // Settings (text fields, so they can hold half-typed values).
  String warmup = '5';
  String iterations = '50';
  String maxSeconds = '';

  /// Providers to measure; empty means only the one chosen on the Run side.
  final Set<String> providers = {};

  bool running = false;
  final List<BenchmarkRun> runs = [];
  DateTime? startedAt;
  StreamSubscription<BenchmarkEvent>? _sub;
  Completer<void>? _waiting;
  int _generation = 0;
  bool _disposed = false;

  /// The providers that will be measured, in the model's own order.
  List<String> get selected {
    final all = owner.signature?.providers ?? const <String>[];
    final chosen = providers.where(all.contains).toList()
      ..sort((a, b) => all.indexOf(a).compareTo(all.indexOf(b)));
    return chosen.isEmpty ? [owner.provider] : chosen;
  }

  void toggleProvider(String name) {
    if (running) return;
    if (!providers.remove(name)) providers.add(name);
    _notify();
  }

  void edit(VoidCallback change) {
    change();
    _notify();
  }

  int? get _warmup => _count(warmup, maxWarmup);
  int? get _iterations => _count(iterations, maxIterations);

  static int? _count(String text, int max) {
    final n = int.tryParse(text.trim());
    return n == null || n < 1 || n > max ? null : n;
  }

  double? get _seconds {
    final text = maxSeconds.trim();
    if (text.isEmpty) return 0;
    final n = double.tryParse(text);
    return n == null || n <= 0 ? null : n;
  }

  /// Why a benchmark cannot start; null when it can.
  String? get blocker {
    if (owner.mode == PlaygroundMode.camera) {
      return 'A camera stream cannot be benchmarked. Choose Vision, Text or '
          'Tensors.';
    }
    final fromInput = owner.runBlocker;
    if (fromInput != null) return fromInput;
    if (_warmup == null) {
      return 'Warm-up runs: a whole number from 1 to $maxWarmup.';
    }
    if (_iterations == null) {
      return 'Timed runs: a whole number from 1 to $maxIterations.';
    }
    if (_seconds == null) return 'Time limit: seconds above 0, or empty.';
    return null;
  }

  Future<void> start() async {
    if (running || blocker != null) return;
    final generation = ++_generation;
    final mode = owner.mode;
    final options = owner.buildOptions();
    final image = mode == PlaygroundMode.image ? owner.imageBytes : null;
    final names = selected;
    running = true;
    startedAt = DateTime.now();
    runs
      ..clear()
      ..addAll(names.map(BenchmarkRun.new));
    _notify();
    for (final run in runs) {
      if (generation != _generation) return;
      await _measure(run, generation, mode.wire, options, image);
      if (_disposed || generation != _generation) return;
      // A refused run (for example a provider that cannot start) would fail
      // the same way for the rest, but another provider may still work.
    }
    running = false;
    _notify();
  }

  Future<void> _measure(
    BenchmarkRun run,
    int generation,
    String mode,
    Map<String, Object?> options,
    Uint8List? image,
  ) async {
    final done = _waiting = Completer<void>();
    _sub = owner.backend
        .benchmark(
          owner.modelPath,
          mode,
          options,
          image: image,
          provider: run.provider,
          warmup: _warmup!,
          iterations: _iterations!,
          maxSeconds: _seconds!,
        )
        .listen(
          (event) {
            if (generation != _generation) return;
            final summary = event.summary;
            if (summary != null) {
              run.summary = summary;
            } else {
              run.phase = event.phase!;
              run.done = event.done;
              run.total = event.total;
              if (event.phase == BenchmarkPhase.measure) run.live.add(event.ms);
            }
            _notify();
          },
          onError: (Object failure) {
            if (generation == _generation) {
              run.error = owner.failureOf(failure, 'The benchmark failed.');
              _notify();
            }
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
    await done.future;
    _sub = null;
  }

  /// Stops the benchmark. The provider being measured is discarded; those
  /// already finished stay.
  void stop() {
    if (!running) return;
    _generation++;
    for (final run in runs) {
      if (!run.finished) run.cancelled = true;
    }
    unawaited(_sub?.cancel());
    _sub = null;
    // A cancelled stream says nothing more, so release the wait here.
    if (_waiting?.isCompleted == false) _waiting!.complete();
    running = false;
    _notify();
  }

  void clear() {
    if (running) return;
    runs.clear();
    startedAt = null;
    _notify();
  }

  /// The numbers of the last session, one row per provider, as CSV.
  String toCsv() {
    final b = StringBuffer(
      'model,provider,mode,warmup,iterations,cold_ms,mean_ms,std_ms,min_ms,'
      'p50_ms,p90_ms,p95_ms,p99_ms,max_ms,throughput_per_s,'
      'model_p50_ms\n',
    );
    for (final run in runs) {
      final s = run.summary;
      if (s == null) continue;
      final l = s.latency;
      String f(double v) => v.toStringAsFixed(3);
      b.writeln(
        [
          _csv(owner.modelName),
          _csv(run.ranOn),
          owner.mode.wire,
          s.warmup,
          s.iterations,
          f(s.coldMs),
          f(l.mean),
          f(l.std),
          f(l.min),
          f(l.p50),
          f(l.p90),
          f(l.p95),
          f(l.p99),
          f(l.max),
          f(s.throughputPerSecond),
          s.inference == null ? '' : f(s.inference!.p50),
        ].join(','),
      );
    }
    return b.toString();
  }

  static String _csv(String v) =>
      v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    unawaited(_sub?.cancel());
    if (_waiting?.isCompleted == false) _waiting!.complete();
    super.dispose();
  }
}
