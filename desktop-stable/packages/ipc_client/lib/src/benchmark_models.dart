import 'playground_models.dart' show decodeJsonObject;

/// Latency numbers over the counted runs, in milliseconds.
class LatencyStats {
  const LatencyStats({
    required this.mean,
    required this.std,
    required this.min,
    required this.max,
    required this.p50,
    required this.p90,
    required this.p95,
    required this.p99,
  });

  factory LatencyStats.fromJson(Map<String, Object?> m) => LatencyStats(
    mean: _n(m['mean']),
    std: _n(m['std']),
    min: _n(m['min']),
    max: _n(m['max']),
    p50: _n(m['p50']),
    p90: _n(m['p90']),
    p95: _n(m['p95']),
    p99: _n(m['p99']),
  );

  final double mean, std, min, max, p50, p90, p95, p99;
}

/// Run counts per equal-width bucket between [low] and [high] (milliseconds).
class LatencyHistogram {
  const LatencyHistogram({
    required this.low,
    required this.high,
    required this.counts,
  });

  factory LatencyHistogram.fromJson(Map<String, Object?> m) => LatencyHistogram(
    low: _n(m['low']),
    high: _n(m['high']),
    counts: [for (final c in (m['counts'] as List? ?? const [])) _i(c)],
  );

  final double low, high;
  final List<int> counts;
}

/// What a finished (or stopped) benchmark measured.
class BenchmarkSummary {
  const BenchmarkSummary({
    required this.coldMs,
    required this.warmup,
    required this.requestedIterations,
    required this.iterations,
    required this.stoppedEarly,
    required this.elapsedSeconds,
    required this.throughputPerSecond,
    required this.latency,
    required this.histogram,
    required this.samples,
    this.inference,
    this.provider = '',
    this.notes = const [],
  });

  factory BenchmarkSummary.fromJson(Map<String, Object?> m) => BenchmarkSummary(
    coldMs: _n(m['cold_ms']),
    warmup: _i(m['warmup']),
    requestedIterations: _i(m['requested_iterations']),
    iterations: _i(m['iterations']),
    stoppedEarly: m['stopped_early'] == true,
    elapsedSeconds: _n(m['elapsed_s']),
    throughputPerSecond: _n(m['throughput_per_s']),
    latency: LatencyStats.fromJson(_map(m['latency_ms'])),
    histogram: LatencyHistogram.fromJson(_map(m['histogram'])),
    samples: [for (final s in (m['samples_ms'] as List? ?? const [])) _n(s)],
    inference: m['inference_ms'] is Map
        ? LatencyStats.fromJson(_map(m['inference_ms']))
        : null,
    provider: m['provider'] is String ? m['provider']! as String : '',
    notes: [for (final n in (m['notes'] as List? ?? const [])) '$n'],
  );

  /// The provider that really ran, and what the service said about it.
  final String provider;
  final List<String> notes;

  /// The first run, which includes loading the model. Not in the statistics.
  final double coldMs;
  final int warmup;
  final int requestedIterations;

  /// Runs that were counted.
  final int iterations;
  final bool stoppedEarly;
  final double elapsedSeconds;
  final double throughputPerSecond;

  /// Wall time of a whole run, as the service sees it.
  final LatencyStats latency;
  final LatencyHistogram histogram;

  /// The wall time of each counted run, in order (an even sample past 1000).
  final List<double> samples;

  /// The model's own time, when its format reports it.
  final LatencyStats? inference;
}

enum BenchmarkPhase { cold, warmup, measure }

/// One step of progress, or the end with its summary.
class BenchmarkEvent {
  const BenchmarkEvent.progress({
    required this.phase,
    required this.done,
    required this.total,
    required this.ms,
  }) : summary = null;

  const BenchmarkEvent.done(this.summary)
    : phase = null,
      done = 0,
      total = 0,
      ms = 0;

  factory BenchmarkEvent.parse(String json) {
    final m = decodeJsonObject(json);
    if (m['event'] == 'done') {
      return BenchmarkEvent.done(BenchmarkSummary.fromJson(_map(m['summary'])));
    }
    return BenchmarkEvent.progress(
      phase: switch (m['phase']) {
        'cold' => BenchmarkPhase.cold,
        'warmup' => BenchmarkPhase.warmup,
        _ => BenchmarkPhase.measure,
      },
      done: _i(m['done']),
      total: _i(m['total']),
      ms: _n(m['ms']),
    );
  }

  final BenchmarkPhase? phase;
  final int done;
  final int total;
  final double ms;
  final BenchmarkSummary? summary;
}

double _n(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};
