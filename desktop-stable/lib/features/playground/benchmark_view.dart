import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'benchmark_controller.dart';
import 'latency_charts.dart';
import 'playground_controller.dart';
import 'playground_options.dart';
import 'playground_widgets.dart';
import 'results_panel.dart' show StateMessage;

/// The settings of a benchmark: how many runs, on which providers.
class BenchmarkSettings extends StatelessWidget {
  const BenchmarkSettings({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final b = controller.benchmark;
    final providers = controller.signature?.providers ?? const <String>[];
    return PanelSection(
      'Benchmark',
      children: [
        Row(
          children: [
            Expanded(
              child: Labeled(
                'Warm-up runs',
                LineField(
                  key: const ValueKey('bench-warmup'),
                  value: b.warmup,
                  enabled: !b.running,
                  onChanged: (v) => b.edit(() => b.warmup = v),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Labeled(
                'Timed runs',
                LineField(
                  key: const ValueKey('bench-iterations'),
                  value: b.iterations,
                  enabled: !b.running,
                  onChanged: (v) => b.edit(() => b.iterations = v),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Labeled(
                'Limit (s)',
                LineField(
                  key: const ValueKey('bench-seconds'),
                  value: b.maxSeconds,
                  hint: 'none',
                  enabled: !b.running,
                  onChanged: (v) => b.edit(() => b.maxSeconds = v),
                ),
              ),
            ),
          ],
        ),
        if (providers.length > 1) ...[
          const Padding(
            padding: EdgeInsets.only(top: 2, bottom: 6),
            child: T('Execution providers to measure', size: 11.5),
          ),
          for (final name in providers)
            CheckRow(
              key: ValueKey('bench-provider-$name'),
              label: shortProvider(name),
              value: b.selected.contains(name),
              onChanged: b.running ? null : (_) => b.toggleProvider(name),
            ),
        ],
        const T(
          'The first run is timed apart as the cold start (it loads the '
          'model). Warm-up runs are not counted.',
          size: 11,
          maxLines: 4,
        ),
      ],
    );
  }
}

/// The right side of the Benchmark tab.
class BenchmarkResults extends StatelessWidget {
  const BenchmarkResults({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final b = controller.benchmark;
    if (controller.mode == PlaygroundMode.camera) {
      return const StateMessage(
        kind: IllustrationKind.empty,
        title: 'Choose an input to benchmark',
        message:
            'A camera stream changes with every frame. Choose Vision, Text '
            'or Tensors above to time the same input again and again.',
      );
    }
    if (b.runs.isEmpty) {
      final blocker = b.blocker;
      return StateMessage(
        kind: IllustrationKind.empty,
        title: 'No benchmark yet',
        message: blocker == null
            ? 'Press Start benchmark to time this input on the model.'
            : 'Set up the input on the left, then press Start benchmark.',
      );
    }
    final done = b.runs.where((r) => r.summary != null).toList();
    return ListView(
      key: const ValueKey('benchmark-results'),
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            T(
              '${controller.modelName} · ${controller.mode.label}',
              size: 12,
              color: p.muted,
            ),
            const Spacer(),
            if (done.isNotEmpty)
              Btn(
                key: const ValueKey('bench-copy'),
                label: 'Copy CSV',
                icon: Icons.copy_rounded,
                outlined: true,
                onClick: () =>
                    Clipboard.setData(ClipboardData(text: b.toCsv())),
              ),
            const SizedBox(width: 6),
            Btn(
              key: const ValueKey('bench-clear'),
              label: 'Clear',
              outlined: true,
              onClick: b.running ? null : b.clear,
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (done.length > 1) _Comparison(runs: done),
        for (final run in b.runs) _RunCard(run: run),
      ],
    );
  }
}

class _RunCard extends StatelessWidget {
  const _RunCard({required this.run});

  final BenchmarkRun run;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = run.summary;
    final (status, color) = switch ((s, run.error, run.cancelled)) {
      (_?, _, _) => (
        s!.stoppedEarly ? 'stopped early' : 'done',
        s.stoppedEarly ? p.warn : p.ok,
      ),
      (_, _?, _) => ('failed', p.err),
      (_, _, true) => ('cancelled', p.muted),
      _ => (_phase(run), p.accent),
    };
    return PanelCard(
      key: ValueKey('bench-run-${run.provider}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              T(
                shortProvider(run.ranOn.isEmpty ? 'CPU' : run.ranOn),
                size: 13,
                weight: FontWeight.w600,
              ),
              const SizedBox(width: 8),
              StatusPill(label: status, color: color),
              const Spacer(),
              if (s != null)
                T(
                  '${s.iterations} timed runs in '
                  '${s.elapsedSeconds.toStringAsFixed(1)} s',
                  size: 11.5,
                  color: p.muted,
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (run.fellBack) ...[
            NoteBox(
              '${shortProvider(run.provider)} was asked for. '
              '${s!.notes.where((n) => n.contains(run.provider)).join(' ')}',
              kind: NoteKind.warning,
            ),
            const SizedBox(height: 8),
          ],
          if (run.error case final e?)
            NoteBox(e.message, kind: NoteKind.error)
          else if (s != null)
            _Summary(summary: s)
          else if (!run.cancelled) ...[
            LinearProgressIndicator(
              value: run.total > 0 ? run.done / run.total : null,
              minHeight: 3,
            ),
            const SizedBox(height: 8),
            LatencySparkline(values: run.live),
          ] else
            T('This measurement was stopped and discarded.', color: p.muted),
        ],
      ),
    );
  }

  static String _phase(BenchmarkRun run) => switch (run.phase) {
    BenchmarkPhase.cold => 'cold start…',
    BenchmarkPhase.warmup => 'warming up ${run.done}/${run.total}',
    BenchmarkPhase.measure => 'timing ${run.done}/${run.total}',
  };
}

class _Summary extends StatelessWidget {
  const _Summary({required this.summary});

  final BenchmarkSummary summary;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final l = summary.latency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Stat('p50', fmtMs(l.p50), emphasis: true),
            _Stat('p90', fmtMs(l.p90)),
            _Stat('p95', fmtMs(l.p95)),
            _Stat('p99', fmtMs(l.p99)),
            _Stat('mean', '${fmtMs(l.mean)} ± ${fmtMs(l.std)}'),
            _Stat('min / max', '${fmtMs(l.min)} / ${fmtMs(l.max)}'),
            _Stat(
              'throughput',
              '${summary.throughputPerSecond.toStringAsFixed(1)}/s',
            ),
            _Stat('cold start', fmtMs(summary.coldMs)),
          ],
        ),
        const SizedBox(height: 12),
        LatencyHistogramChart(
          histogram: summary.histogram,
          p50: l.p50,
          p95: l.p95,
        ),
        const SizedBox(height: 10),
        LatencySparkline(values: summary.samples),
        const SizedBox(height: 2),
        T('Each timed run, in order', size: 10.5, color: p.muted),
        if (summary.inference case final i?) ...[
          const SizedBox(height: 8),
          T(
            'The model alone (without preparing the input): p50 '
            '${fmtMs(i.p50)}, p95 ${fmtMs(i.p95)}.',
            size: 11.5,
            color: p.muted,
            maxLines: 3,
          ),
        ],
        if (summary.stoppedEarly)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NoteBox(
              'Stopped after ${summary.iterations} of '
              '${summary.requestedIterations} runs (the time limit).',
              kind: NoteKind.warning,
            ),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.emphasis = false});

  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: emphasis ? p.selected : p.field,
        borderRadius: BorderRadius.circular(kRadiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          T(label, size: 11, color: emphasis ? p.selectedText : p.muted),
          MonoText(
            value,
            size: 13,
            weight: FontWeight.w600,
            color: emphasis ? p.selectedText : p.text,
          ),
        ],
      ),
    );
  }
}

/// Providers side by side, with how much faster the quickest is.
class _Comparison extends StatelessWidget {
  const _Comparison({required this.runs});

  final List<BenchmarkRun> runs;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final best = runs.reduce(
      (a, b) => a.summary!.latency.p50 <= b.summary!.latency.p50 ? a : b,
    );
    final slowest = runs.reduce(
      (a, b) => a.summary!.latency.p50 >= b.summary!.latency.p50 ? a : b,
    );
    final ratio = slowest.summary!.latency.p50 / best.summary!.latency.p50;
    Widget cell(String text, {bool head = false, bool mono = true}) => Padding(
      padding: EdgeInsets.symmetric(vertical: head ? 7 : 9, horizontal: 8),
      child: mono && !head
          ? MonoText(text, size: 12)
          : T(
              text,
              size: head ? 11.5 : 12.5,
              weight: head ? FontWeight.w600 : FontWeight.w400,
              color: head ? p.muted : null,
            ),
    );
    return PanelCard(
      key: const ValueKey('bench-comparison'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const T('Providers compared', size: 13, weight: FontWeight.w600),
          const SizedBox(height: 6),
          T(
            ratio > 1.02
                ? '${shortProvider(best.ranOn)} is '
                      '${ratio.toStringAsFixed(2)}× faster than '
                      '${shortProvider(slowest.ranOn)} (median).'
                : 'No provider is clearly faster (median).',
            size: 12,
            color: p.muted,
            maxLines: 2,
          ),
          const SizedBox(height: 8),
          Table(
            columnWidths: const {0: FlexColumnWidth(2)},
            children: [
              TableRow(
                decoration: BoxDecoration(
                  color: p.field,
                  borderRadius: BorderRadius.circular(kRadiusControl),
                ),
                children: [
                  cell('Provider', head: true),
                  cell('p50', head: true),
                  cell('p95', head: true),
                  cell('p99', head: true),
                  cell('per second', head: true),
                  cell('cold start', head: true),
                ],
              ),
              for (final r in runs)
                TableRow(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  children: [
                    cell(shortProvider(r.ranOn), mono: false),
                    cell(fmtMs(r.summary!.latency.p50)),
                    cell(fmtMs(r.summary!.latency.p95)),
                    cell(fmtMs(r.summary!.latency.p99)),
                    cell(r.summary!.throughputPerSecond.toStringAsFixed(1)),
                    cell(fmtMs(r.summary!.coldMs)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
