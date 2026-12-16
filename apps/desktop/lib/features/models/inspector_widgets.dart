import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_graph_view/ml_studio_graph_view.dart';

import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'model_list.dart' show formatBytes;

/// `1,234,567` for exact counts.
String formatCount(int value) {
  final digits = '$value';
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// `11.7 M` for large counts, exact below 10,000.
String compactCount(int value) {
  if (value < 10000) return formatCount(value);
  const units = [(1e9, 'B'), (1e6, 'M'), (1e3, 'K')];
  for (final (size, unit) in units) {
    if (value >= size) return '${(value / size).toStringAsFixed(1)} $unit';
  }
  return formatCount(value);
}

/// States whether a shape was declared, inferred or is unknown.
String describeTensor(TensorInfo info) => [
  info.dtype,
  info.shapeLabel,
  info.provenance,
  if (info.isDynamic) 'dynamic',
  if (info.byteSize case final size?) formatBytes(size),
  if (info.external) 'external data',
  if (info.quantization case final q?) q.summary,
].join(' · ');

/// A clickable reference to another node of the graph.
class NodeLink extends StatelessWidget {
  const NodeLink({
    super.key,
    required this.label,
    required this.onTap,
    this.caption,
  });

  final String label;
  final String? caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onTap,
      builder: (context, hovered) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(
          children: [
            Icon(
              Icons.subdirectory_arrow_right_rounded,
              size: 12,
              color: p.muted,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: T(
                label,
                size: 11,
                weight: FontWeight.w500,
                color: hovered ? p.text : p.accent,
                maxLines: 1,
              ),
            ),
            if (caption != null) ...[
              const SizedBox(width: 5),
              Flexible(child: MonoText(caption!, size: 10, color: p.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(3),
    ),
    child: T(label, size: 9.5, weight: FontWeight.w600, color: color),
  );
}

/// One tensor of a node or graph: its names, type, value summary and what it
/// connects to.
class TensorCard extends StatelessWidget {
  const TensorCard({
    super.key,
    required this.name,
    required this.info,
    this.formalName,
    this.isParameter = false,
    this.links = const [],
    this.onNameTap,
    this.note,
    this.onViewValues,
  });

  final String name;

  /// Null when the file has no metadata for the tensor.
  final TensorInfo? info;

  /// The operator schema's name for this slot, such as `W`.
  final String? formalName;
  final bool isParameter;
  final List<Widget> links;
  final VoidCallback? onNameTap;
  final String? note;

  /// Opens the values viewer for a stored tensor.
  final VoidCallback? onViewValues;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final tensor = info;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: p.border.withValues(alpha: 0.6)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (formalName != null) ...[
                MonoText(
                  formalName!,
                  size: 11,
                  weight: FontWeight.w700,
                  color: p.accent,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: onNameTap == null
                    ? MonoText(name, size: 11, color: p.text, selectable: true)
                    : HoverBuilder(
                        cursor: SystemMouseCursors.click,
                        onTap: onNameTap,
                        builder: (context, hovered) => MonoText(
                          name,
                          size: 11,
                          color: hovered ? p.text : p.accent,
                        ),
                      ),
              ),
              if (isParameter) ...[
                const SizedBox(width: 4),
                _Tag('parameter', p.ok),
              ],
            ],
          ),
          const SizedBox(height: 3),
          if (tensor == null)
            T('no metadata (unknown)', size: 11, color: p.muted)
          else
            MonoText(
              describeTensor(tensor),
              size: 10.5,
              color: p.text,
              softWrap: true,
              maxLines: 3,
            ),
          if (note != null) ...[
            const SizedBox(height: 2),
            T(note!, size: 10.5, color: p.muted, maxLines: 2),
          ],
          if (tensor?.stats case final stats?) ...[
            const SizedBox(height: 5),
            TensorStatsView(stats: stats),
          ],
          if (onViewValues != null)
            HoverBuilder(
              key: ValueKey('view-values-$name'),
              cursor: SystemMouseCursors.click,
              onTap: onViewValues,
              builder: (context, hovered) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: T(
                  'View values',
                  size: 11,
                  weight: FontWeight.w600,
                  color: hovered ? p.text : p.accent,
                ),
              ),
            ),
          if (links.isNotEmpty) ...[const SizedBox(height: 4), ...links],
        ],
      ),
    );
  }
}

/// Worker-computed value statistics, labelled exact, partial or unavailable.
class TensorStatsView extends StatelessWidget {
  const TensorStatsView({super.key, required this.stats});

  final TensorStats stats;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final (label, color) = switch (stats.status) {
      'exact' => ('EXACT', p.ok),
      'partial' => ('PARTIAL', p.warn),
      _ => ('UNAVAILABLE', p.muted),
    };
    Widget cell(String name, Object? value) => Padding(
      padding: const EdgeInsets.only(right: 12, bottom: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          T(name, size: 10, color: p.muted),
          const SizedBox(width: 4),
          MonoText(
            value == null ? '–' : shortValue(value),
            size: 10.5,
            color: p.text,
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('tensor-stats'),
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Tag(label, color),
              const SizedBox(width: 6),
              Expanded(
                child: T(
                  '${formatCount(stats.elementCount)} elements'
                  '${stats.status == 'partial' ? ' · ${formatCount(stats.analyzedCount)} analysed' : ''}',
                  size: 10.5,
                  color: p.muted,
                  maxLines: 1,
                ),
              ),
            ],
          ),
          if (stats.reason != null) ...[
            const SizedBox(height: 3),
            T(stats.reason!, size: 10.5, color: p.muted, maxLines: 3),
          ],
          if (!stats.isUnavailable) ...[
            const SizedBox(height: 5),
            Wrap(
              children: [
                cell('min', stats.min),
                cell('max', stats.max),
                cell('mean', stats.mean),
                cell('std', stats.std),
                if (stats.nonFiniteCount > 0)
                  cell('non-finite', stats.nonFiniteCount),
              ],
            ),
            if (stats.firstValues.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T('first', size: 10, color: p.muted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: MonoText(
                      stats.firstValues.map(shortValue).join(', '),
                      size: 10.5,
                      color: p.text,
                      softWrap: true,
                      maxLines: 3,
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// A node attribute with its type; long lists open on demand.
class AttributeRow extends StatefulWidget {
  const AttributeRow({
    super.key,
    required this.attribute,
    this.description,
    this.required = false,
    this.onOpenSubgraph,
  });

  final NodeAttribute attribute;
  final String? description;
  final bool required;
  final ValueChanged<String>? onOpenSubgraph;

  @override
  State<AttributeRow> createState() => _AttributeRowState();
}

const _inlineItems = 8;

class _AttributeRowState extends State<AttributeRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final attribute = widget.attribute;
    final value = attribute.value;
    Widget body;
    if (attribute.graphIds.isNotEmpty) {
      body = Wrap(
        spacing: 6,
        children: [
          for (final id in attribute.graphIds)
            NodeLink(
              label: 'Open ${attribute.name} subgraph',
              onTap: () => widget.onOpenSubgraph?.call(id),
            ),
        ],
      );
    } else if (value is Map<String, dynamic>) {
      body = TensorCard(
        name: value['name'] as String? ?? '',
        info: TensorInfo.fromJson(value),
      );
    } else if (value is List) {
      final long = value.length > _inlineItems;
      final shown = _expanded || !long
          ? value
          : value.take(_inlineItems).toList();
      final total = attribute.totalItems ?? value.length;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoText(
            '[${shown.map(shortValue).join(', ')}${long && !_expanded ? ', …' : ''}]',
            size: 10.5,
            color: p.text,
            softWrap: true,
            maxLines: _expanded ? null : 3,
            selectable: _expanded,
          ),
          if (long || attribute.totalItems != null)
            HoverBuilder(
              cursor: SystemMouseCursors.click,
              onTap: long ? () => setState(() => _expanded = !_expanded) : null,
              builder: (context, hovered) => Padding(
                padding: const EdgeInsets.only(top: 2),
                child: T(
                  '${_expanded ? 'Show fewer' : 'Show all'} · '
                  '${formatCount(total)} items'
                  '${attribute.totalItems != null ? ' (first ${formatCount(value.length)} kept)' : ''}',
                  size: 10.5,
                  color: hovered ? p.text : p.accent,
                ),
              ),
            ),
        ],
      );
    } else {
      body = MonoText(
        '$value',
        size: 10.5,
        color: p.text,
        softWrap: true,
        maxLines: null,
        selectable: true,
      );
    }
    final description = widget.description;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: p.border.withValues(alpha: 0.6)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tooltip(
                message: description == null || description.isEmpty
                    ? attribute.name
                    : description,
                waitDuration: const Duration(milliseconds: 400),
                child: T(
                  attribute.name,
                  size: 11,
                  weight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              const SizedBox(width: 6),
              MonoText(attribute.type, size: 10, color: p.muted),
              if (widget.required) ...[
                const SizedBox(width: 5),
                _Tag('required', p.warn),
              ],
            ],
          ),
          const SizedBox(height: 2),
          body,
        ],
      ),
    );
  }
}

/// Operator documentation from the ONNX schema: the first paragraph, and the
/// full text on demand.
class OperatorDocView extends StatefulWidget {
  const OperatorDocView({super.key, required this.info, required this.opset});

  final OperatorInfo info;

  /// The model's opset version for the operator's domain.
  final int? opset;

  @override
  State<OperatorDocView> createState() => _OperatorDocViewState();
}

class _OperatorDocViewState extends State<OperatorDocView> {
  bool _full = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final info = widget.info;
    final hasMore = info.doc.trim().length > info.summary.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _Tag('since opset ${info.sinceVersion}', p.accent),
            if (widget.opset != null)
              _Tag('model opset ${widget.opset}', p.muted),
            if (info.deprecated) _Tag('deprecated', p.err),
          ],
        ),
        const SizedBox(height: 6),
        if (!_full)
          T(info.summary, size: 11, color: p.text, maxLines: 8)
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: SingleChildScrollView(
              child: SelectableText(
                info.doc.trim(),
                style: TextStyle(fontSize: 11, color: p.text, height: 1.35),
              ),
            ),
          ),
        if (hasMore)
          HoverBuilder(
            cursor: SystemMouseCursors.click,
            onTap: () => setState(() => _full = !_full),
            builder: (context, hovered) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: T(
                _full ? 'Show summary only' : 'Show full documentation',
                size: 10.5,
                color: hovered ? p.text : p.accent,
              ),
            ),
          ),
      ],
    );
  }
}

/// Node counts per operator type. Tapping a row filters the graph to it.
class OperatorHistogram extends StatelessWidget {
  const OperatorHistogram({
    super.key,
    required this.counts,
    required this.selected,
    required this.onTap,
  });

  final List<MapEntry<String, int>> counts;
  final String? selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final most = counts.isEmpty ? 1 : counts.first.value;
    return Column(
      children: [
        for (final entry in counts)
          HoverBuilder(
            key: ValueKey('histogram-${entry.key}'),
            cursor: SystemMouseCursors.click,
            onTap: () => onTap(entry.key),
            builder: (context, hovered) {
              final active = selected == entry.key;
              final color =
                  defaultCategoryColors[OperatorCategory.of(entry.key)]!;
              return Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: active
                      ? p.accent.withValues(alpha: 0.14)
                      : (hovered ? p.hover : Colors.transparent),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 124,
                      child: T(
                        entry.key,
                        size: 11,
                        weight: active ? FontWeight.w600 : FontWeight.w400,
                        color: active ? p.accent : p.text,
                        maxLines: 1,
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: entry.value / most,
                          child: Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    MonoText('${entry.value}', size: 10.5, color: p.muted),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

/// A short sentence under a section when it has no content.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: T(text, size: 11.5, color: context.pal.muted, maxLines: 3),
  );
}

/// Green, amber or red for how well an operator is understood.
Color supportColor(Pal p, String level) => switch (level) {
  'full' => p.ok,
  'partial' => p.warn,
  _ => p.err,
};
