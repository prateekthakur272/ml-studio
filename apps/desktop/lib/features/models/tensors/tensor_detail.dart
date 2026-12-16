import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../../components/buttons.dart';
import '../../../components/text.dart';
import '../../../theme/theme.dart';
import '../inspector_widgets.dart';
import '../model_list.dart' show formatBytes;
import 'tensor_browser_controller.dart';
import 'tensor_values_view.dart';

/// The selected tensor: what it is, its statistics and its values.
class TensorDetail extends StatelessWidget {
  const TensorDetail({
    super.key,
    required this.controller,
    required this.tensor,
  });

  final TensorBrowserController controller;
  final TensorInfo tensor;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final count = tensor.elementCount;
    final values = controller.valuesOf(tensor);
    final facts = <(String, String)>[
      ('Type', tensor.dtype),
      if (tensor.sourceDtype case final source?) ('Source type', source),
      ('Shape', tensor.shapeLabel),
      ('Rank', tensor.shape == null ? 'unknown' : '${tensor.shape!.length}'),
      ('Elements', count == null ? 'unknown' : formatCount(count)),
      if (tensor.byteSize case final bytes?)
        ('Stored size', '${formatBytes(bytes)} (${formatCount(bytes)} B)'),
      if (tensor.quantization case final q?) ('Quantization', q.summary),
    ];
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: T(
        text,
        size: 10.5,
        weight: FontWeight.w700,
        color: p.muted,
        letterSpacing: 0.7,
      ),
    );
    // The name and the close button stay put while the rest scrolls.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: MonoText(
                  tensor.name,
                  size: 12,
                  weight: FontWeight.w700,
                  color: p.text,
                  selectable: true,
                  maxLines: null,
                ),
              ),
              IconBtn(
                tooltip: 'Close tensor details',
                icon: Icons.close_rounded,
                size: 22,
                iconSize: 13,
                onClick: () => controller.select(null),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            key: ValueKey('detail-${tensor.name}'),
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              for (final (label, value) in facts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 88,
                        child: T(label, size: 11, color: p.muted),
                      ),
                      Expanded(
                        child: MonoText(
                          value,
                          size: 11,
                          color: p.text,
                          softWrap: true,
                          maxLines: 3,
                        ),
                      ),
                    ],
                  ),
                ),
              heading('STATISTICS'),
              _statistics(context),
              heading('VALUES'),
              if (values == null)
                const EmptyNote(
                  'The shape is not fixed, so values cannot be read.',
                )
              else
                TensorValuesView(
                  key: ValueKey('values-${tensor.name}'),
                  controller: values,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statistics(BuildContext context) {
    final p = context.pal;
    final name = tensor.name;
    Widget compute(String label) => Align(
      alignment: Alignment.centerLeft,
      child: Btn(
        key: const ValueKey('compute-stats'),
        label: label,
        icon: Icons.functions_rounded,
        height: 28,
        onClick: () => controller.computeStats(name),
      ),
    );
    return switch (controller.statsOf(name)) {
      null => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(
            'Computed on request: the worker reads the tensor in chunks.',
            size: 11,
            color: p.muted,
            maxLines: 2,
          ),
          const SizedBox(height: 6),
          compute('Compute statistics'),
        ],
      ),
      StatsRunning() => Row(
        key: const ValueKey('stats-running'),
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
          ),
          const SizedBox(width: 8),
          Expanded(child: T('Computing…', size: 11.5, color: p.muted)),
          Btn(
            key: const ValueKey('cancel-stats'),
            label: 'Cancel',
            height: 26,
            outlined: true,
            onClick: () => controller.cancelStats(name),
          ),
        ],
      ),
      StatsCancelled() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T('Calculation cancelled.', size: 11, color: p.muted),
          const SizedBox(height: 6),
          compute('Compute again'),
        ],
      ),
      StatsFailed(:final error) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TensorErrorBox(error: error),
          const SizedBox(height: 6),
          compute('Try again'),
        ],
      ),
      StatsDone(:final result) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TensorStatsView(
            stats: TensorStats.fromJson({
              'status': result.exact ? 'exact' : 'partial',
              'reason': result.exact
                  ? null
                  : 'Computed over an evenly spaced sample, not every value.',
              'element_count': result.elementCount,
              'analyzed_count': result.sampledElements,
              'min': result.min,
              'max': result.max,
              'mean': result.mean,
              'std': result.std,
            }),
          ),
          const SizedBox(height: 4),
          MonoText(
            'zeros ${formatCount(result.zeroCount)} · '
            'NaN ${formatCount(result.nanCount)} · '
            'Inf ${formatCount(result.infCount)}',
            size: 10.5,
            color: p.muted,
          ),
        ],
      ),
    };
  }
}
