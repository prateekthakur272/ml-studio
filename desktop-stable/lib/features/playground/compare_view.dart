import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'compare_logic.dart';
import 'playground_controller.dart';
import 'playground_options.dart';
import 'playground_widgets.dart';
import 'results_panel.dart' show StateMessage;

String _num(double v) {
  if (v == 0) return '0';
  final a = v.abs();
  if (a >= 1000 || a < 0.0001) return v.toStringAsExponential(2);
  return v.toStringAsPrecision(4);
}

/// What is run, and on what: the left side of the Compare tab.
class CompareSettings extends StatelessWidget {
  const CompareSettings({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller.compare;
    final siblings = controller.siblingModels();
    DropdownField<String> providers(
      List<String> names,
      String value,
      ValueChanged<String> onChanged,
      Key key,
    ) => DropdownField<String>(
      key: key,
      value: names.contains(value) ? value : '',
      items: names.isEmpty
          ? const [('', 'CPU')]
          : [for (final n in names) (n, shortProvider(n))],
      onChanged: c.running ? null : onChanged,
    );
    return PanelSection(
      'Compare',
      children: [
        Labeled(
          'Run A · ${controller.modelName}',
          providers(
            c.providersA,
            c.effectiveA,
            c.setProviderA,
            const ValueKey('compare-provider-a'),
          ),
        ),
        Labeled(
          'Run B · model',
          DropdownField<String>(
            key: const ValueKey('compare-model-b'),
            value: c.otherPath ?? '',
            items: [
              ('', 'Same model (${controller.modelName})'),
              for (final m in siblings) (m.path, m.name),
            ],
            onChanged: c.running
                ? null
                : (v) => c.chooseOther(v.isEmpty ? null : v),
          ),
          hint: siblings.isEmpty
              ? 'Import another ONNX model into the project to compare two '
                    'models, such as a model and its quantised version.'
              : null,
        ),
        Labeled(
          'Run B · provider',
          providers(
            c.providersB,
            c.effectiveB,
            c.setProviderB,
            const ValueKey('compare-provider-b'),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Labeled(
                'Relative tolerance',
                LineField(
                  key: const ValueKey('compare-rtol'),
                  value: c.rtol,
                  mono: true,
                  enabled: !c.running,
                  onChanged: (v) => c.edit(() => c.rtol = v),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Labeled(
                'Absolute tolerance',
                LineField(
                  key: const ValueKey('compare-atol'),
                  value: c.atol,
                  mono: true,
                  enabled: !c.running,
                  onChanged: (v) => c.edit(() => c.atol = v),
                ),
              ),
            ),
          ],
        ),
        const T(
          'Both runs get the input below. An element matches when '
          '|A − B| ≤ absolute + relative · |B|.',
          size: 11,
          maxLines: 3,
        ),
      ],
    );
  }
}

/// The report: the verdict, the numbers per output, and the answers side by side.
class CompareResults extends StatelessWidget {
  const CompareResults({super.key, required this.controller});

  final PlaygroundController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller.compare;
    if (controller.mode == PlaygroundMode.camera) {
      return const StateMessage(
        kind: IllustrationKind.empty,
        title: 'Choose an input to compare',
        message:
            'A camera stream changes with every frame. Choose Vision, Text '
            'or Tensors above to give both runs the very same input.',
      );
    }
    if (c.running) {
      return StateMessage(
        kind: IllustrationKind.working,
        title: 'Comparing…',
        message:
            'Run A on ${shortProvider(c.effectiveA)}, then run B on '
            '${shortProvider(c.effectiveB)}.',
        actions: [
          Btn(label: 'Cancel', danger: true, outlined: true, onClick: c.cancel),
        ],
      );
    }
    final a = c.resultA, b = c.resultB;
    if (c.errorA != null || c.errorB != null) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (c.errorA case final e?)
            NoteBox('Run A failed: ${e.message}', kind: NoteKind.error),
          if (c.errorB case final e?) ...[
            if (a != null)
              NoteBox(
                'Run A finished in ${fmtMs(a.timings.total)}.',
                kind: NoteKind.info,
              ),
            NoteBox('Run B failed: ${e.message}', kind: NoteKind.error),
          ],
        ],
      );
    }
    final found = c.comparison;
    if (a == null || b == null || found == null) {
      final blocker = c.blocker;
      return StateMessage(
        kind: IllustrationKind.empty,
        title: 'No comparison yet',
        message: blocker == null
            ? 'Press Compare to run the input on both and diff every output.'
            : 'Set up the runs on the left, then press Compare.',
      );
    }
    return ListView(
      key: const ValueKey('compare-results'),
      padding: const EdgeInsets.all(14),
      children: [
        for (final (run, result, asked) in [
          ('A', a, c.effectiveA),
          ('B', b, c.effectiveB),
        ])
          if (_ranOn(result, asked) != asked) ...[
            NoteBox(
              'Run $run asked for ${shortProvider(asked)}. '
              '${result.notes.where((n) => n.contains(asked)).join(' ')}',
              kind: NoteKind.warning,
            ),
            const SizedBox(height: 10),
          ],
        _Verdict(
          comparison: found,
          nameA: controller.modelName,
          nameB: c.nameB,
        ),
        for (final o in found.outputs) _OutputCard(diff: o),
        _Answers(a: a, b: b, nameA: controller.modelName, nameB: c.nameB),
        _Timing(
          a: a,
          b: b,
          labelA:
              '${controller.modelName} · ${shortProvider(_ranOn(a, c.effectiveA))}',
          labelB: '${c.nameB} · ${shortProvider(_ranOn(b, c.effectiveB))}',
        ),
      ],
    );
  }
}

/// The provider that did the work; the one asked for when the result says none.
String _ranOn(InferenceResult result, String asked) =>
    asked.isEmpty || result.provider.isEmpty ? asked : result.provider;

class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.comparison,
    required this.nameA,
    required this.nameB,
  });

  final Comparison comparison;
  final String nameA;
  final String nameB;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (title, detail, color, icon) = !comparison.comparable
        ? (
            comparison.outputs.isEmpty
                ? 'The outputs cannot be compared'
                : 'Some outputs cannot be compared',
            comparison.outputs.isEmpty
                ? 'This format does not send whole outputs, so only the '
                      'answers below can be set side by side.'
                : 'See the notes under each output.',
            p.warn,
            Icons.help_outline_rounded,
          )
        : comparison.matches
        ? (
            'The outputs match',
            'Every element is within the tolerance. The largest '
                'difference is ${_num(comparison.maxAbs)}.',
            p.ok,
            Icons.check_circle_outline_rounded,
          )
        : (
            'The outputs differ',
            'The largest difference is ${_num(comparison.maxAbs)}, beyond '
                'the tolerance (relative ${_num(comparison.tolerance.rtol)}, '
                'absolute ${_num(comparison.tolerance.atol)}).',
            p.err,
            Icons.error_outline_rounded,
          );
    return NoteBox(
      detail,
      key: const ValueKey('compare-verdict'),
      title: title,
      icon: icon,
      kind: color == p.err
          ? NoteKind.error
          : color == p.ok
          ? NoteKind.success
          : NoteKind.warning,
    );
  }
}

class _OutputCard extends StatelessWidget {
  const _OutputCard({required this.diff});

  final OutputDiff diff;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final d = diff;
    final (status, color) = !d.comparable
        ? ('not compared', p.warn)
        : d.matches
        ? ('match', p.ok)
        : ('differs', p.err);
    return PanelCard(
      key: ValueKey('compare-output-${d.name}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MonoText(d.name, size: 12.5, weight: FontWeight.w600),
              const SizedBox(width: 8),
              StatusPill(label: status, color: color),
              const Spacer(),
              if (d.comparable)
                MonoText(
                  '[${d.shapeA.join(', ')}]',
                  size: 11.5,
                  color: p.muted,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (d.problem case final why?)
            T(why, size: 12, color: p.muted, maxLines: 3)
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Fig('max |A − B|', _num(d.maxAbs), emphasis: !d.matches),
                _Fig('mean |A − B|', _num(d.meanAbs)),
                _Fig('RMSE', _num(d.rmse)),
                _Fig('max relative', _num(d.maxRel)),
                _Fig(
                  'cosine',
                  d.cosine == null ? '–' : d.cosine!.toStringAsFixed(6),
                ),
                _Fig('outside tolerance', '${d.outside} of ${d.count}'),
                if (d.mismatched > 0)
                  _Fig('NaN / inf differ', '${d.mismatched}', emphasis: true),
              ],
            ),
            if (d.maxAt >= 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: T(
                  'Largest difference at element ${d.maxAt}.',
                  size: 11.5,
                  color: p.muted,
                ),
              ),
            if (d.sameTop1 != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: T(
                  d.sameTop1!
                      ? 'Both pick the same top class (#${d.top1A}).'
                      : 'The top class differs: A picks #${d.top1A}, B '
                            'picks #${d.top1B}.',
                  size: 12,
                  weight: FontWeight.w600,
                  color: d.sameTop1! ? p.ok : p.err,
                  maxLines: 2,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Fig extends StatelessWidget {
  const _Fig(this.label, this.value, {this.emphasis = false});

  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: emphasis ? p.err.withValues(alpha: 0.16) : p.field,
        borderRadius: BorderRadius.circular(kRadiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          T(label, size: 11, color: emphasis ? p.err : p.muted),
          MonoText(
            value,
            size: 12.5,
            weight: FontWeight.w600,
            color: emphasis ? p.err : p.text,
          ),
        ],
      ),
    );
  }
}

/// The top answers of each run, in two columns.
class _Answers extends StatelessWidget {
  const _Answers({
    required this.a,
    required this.b,
    required this.nameA,
    required this.nameB,
  });

  final InferenceResult a, b;
  final String nameA, nameB;

  List<Widget> _rows(BuildContext context, InferenceResult r) {
    final p = context.pal;
    final top = r.predictions.firstOrNull;
    if (top == null) {
      return [T('No ranked answer.', size: 12, color: p.muted)];
    }
    if (top.isDetection) {
      return [T('${top.boxes.length} boxes found.', size: 12)];
    }
    return [
      for (final (i, e) in top.topK.take(5).indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            children: [
              SizedBox(
                width: 16,
                child: T('${i + 1}', size: 11, color: p.muted),
              ),
              Expanded(
                child: T(e.label ?? 'class ${e.index}', size: 12, maxLines: 1),
              ),
              MonoText('${(e.score * 100).toStringAsFixed(1)}%', size: 11.5),
            ],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return PanelCard(
      key: const ValueKey('compare-answers'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, r) in [('A · $nameA', a), ('B · $nameB', b)])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    T(
                      label,
                      size: 11.5,
                      weight: FontWeight.w600,
                      color: p.muted,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 6),
                    ..._rows(context, r),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Timing extends StatelessWidget {
  const _Timing({
    required this.a,
    required this.b,
    required this.labelA,
    required this.labelB,
  });

  final InferenceResult a, b;
  final String labelA, labelB;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final ia = a.timings.inference, ib = b.timings.inference;
    final faster = ia != null && ib != null && ia > 0 && ib > 0
        ? (ib < ia
              ? 'B is ${(ia / ib).toStringAsFixed(2)}× faster in this one run.'
              : 'A is ${(ib / ia).toStringAsFixed(2)}× faster in this one run.')
        : null;
    return PanelCard(
      key: const ValueKey('compare-timing'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const T('Time of one run', size: 13, weight: FontWeight.w600),
          const SizedBox(height: 6),
          for (final (label, r) in [(labelA, a), (labelB, b)])
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  Expanded(child: T(label, size: 12, maxLines: 1)),
                  MonoText(
                    'model ${fmtMs(r.timings.inference)} · total '
                    '${fmtMs(r.timings.total)}',
                    size: 11.5,
                  ),
                ],
              ),
            ),
          if (faster != null) ...[
            const SizedBox(height: 4),
            T(
              '$faster One run is noisy: use Benchmark for a fair figure.',
              size: 11.5,
              color: p.muted,
              maxLines: 2,
            ),
          ],
        ],
      ),
    );
  }
}
