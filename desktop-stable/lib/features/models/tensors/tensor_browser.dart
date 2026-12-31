import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../playground/playground_widgets.dart'
    show DropdownField, NoteBox, NoteKind, SegmentItem, Segmented;
import '../../../components/buttons.dart';
import '../../../components/chips.dart';
import '../../../components/fields.dart';
import '../../../components/layout.dart';
import '../../../components/modifiers.dart';
import '../../../components/text.dart';
import '../../../theme/theme.dart';
import '../inspector_widgets.dart';
import '../model_formats.dart';
import '../model_list.dart' show formatBytes;
import 'format_details.dart';
import 'tensor_browser_controller.dart';
import 'tensor_catalog.dart';
import 'tensor_detail.dart';

const _rowHeight = 30.0;

/// Below this width the details replace the list instead of sitting beside it.
const _sideBySide = 640.0;

/// The view of a model that holds weights and no graph.
class TensorBrowser extends StatefulWidget {
  const TensorBrowser({
    super.key,
    required this.controller,
    this.onOpenPlayground,
    this.playgroundReason,
    this.onMakeRunnable,
  });

  final TensorBrowserController controller;
  final VoidCallback? onOpenPlayground;

  /// Why the model cannot be run; the button is then disabled.
  final String? playgroundReason;

  /// Turns these weights into a runnable ONNX model; the button is hidden when null.
  final VoidCallback? onMakeRunnable;

  @override
  State<TensorBrowser> createState() => _TensorBrowserState();
}

class _TensorBrowserState extends State<TensorBrowser> {
  late final _search = TextEditingController(text: c.filter.query);

  TensorBrowserController get c => widget.controller;

  @override
  void didUpdateWidget(TensorBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != c) _search.text = c.filter.query;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Container(
        color: p.bg,
        child: LayoutBuilder(
          builder: (context, size) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // In a short window the header scrolls instead of overflowing.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.maxHeight * 0.45),
                child: SingleChildScrollView(child: _header(context)),
              ),
              Expanded(
                child: switch (c.tab) {
                  BrowserTab.tensors => _tensors(context),
                  BrowserTab.details => FormatDetailsPanel(
                    details: c.ir.formatDetails,
                  ),
                  BrowserTab.warnings => _warnings(context),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- header -------------------------------------------------------------

  (String, String) get _explanation {
    if (c.ir.formatDetails['layout'] == 'torchscript') {
      return (
        'Only the stored weights can be shown',
        'This is a TorchScript archive. ML Studio does not read its graph or '
            'run it; it lists the tensors stored inside.',
      );
    }
    final how = switch (c.ir.sourceFormat) {
      'pytorch' =>
        'The layers that use them are defined in Python code that is not in '
            'the file',
      'gguf' =>
        'The network itself is built by the program that loads the file',
      _ => 'How they connect is not in the file',
    };
    final chats =
        c.ir.sourceFormat == 'gguf' &&
        widget.onOpenPlayground != null &&
        widget.playgroundReason == null;
    return (
      "This file holds weights, not the model's structure",
      'It stores named arrays of numbers. $how, so ML Studio can list and '
          'inspect the tensors but cannot draw a graph'
          '${chats ? '. You can chat with it in the Playground.' : ' or run the model.'}',
    );
  }

  Widget _header(BuildContext context) {
    final p = context.pal;
    final (title, body) = _explanation;
    final catalog = c.catalog;
    final quantization = _quantizationSummary();
    Widget figure(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        T(label, size: 10, color: p.muted),
        const SizedBox(height: 1),
        MonoText(value, size: 13, weight: FontWeight.w700, color: p.text),
      ],
    );
    final dtypes = catalog.dtypeCounts;
    return DrawBottomBorder(
      color: p.border,
      child: Container(
        color: p.panel,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NoteBox(
              body,
              key: const ValueKey('weights-banner'),
              title: title,
              kind: NoteKind.warning,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  label: formatName(c.ir.sourceFormat),
                  color: p.accent,
                ),
                StatusPill(label: 'weights only', color: p.warn),
                StatusPill(
                  label: '${c.ir.supportLevel} support',
                  color: supportColor(p, c.ir.supportLevel),
                ),
                figure('Tensors', formatCount(catalog.tensors.length)),
                figure('Parameters', compactCount(catalog.totalParameters)),
                figure('Stored size', formatBytes(catalog.totalBytes)),
                if (widget.playgroundReason case final reason?)
                  Tooltip(
                    message: reason,
                    child: const Btn(
                      key: ValueKey('browser-playground'),
                      label: 'Playground',
                      icon: Icons.play_circle_outline_rounded,
                      height: 28,
                      outlined: true,
                    ),
                  )
                else if (widget.onOpenPlayground != null)
                  Btn(
                    key: const ValueKey('browser-playground'),
                    label: 'Playground',
                    icon: Icons.play_circle_outline_rounded,
                    height: 28,
                    outlined: true,
                    onClick: widget.onOpenPlayground,
                  ),
                if (widget.onMakeRunnable != null)
                  Btn(
                    key: const ValueKey('browser-make-runnable'),
                    label: 'Make runnable (ONNX)…',
                    icon: Icons.transform_rounded,
                    height: 28,
                    outlined: true,
                    onClick: widget.onMakeRunnable,
                  ),
              ],
            ),
            if (quantization != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: T(
                  'Quantized: $quantization',
                  size: 11,
                  color: p.muted,
                  maxLines: 2,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Segmented<BrowserTab>(
                  tint: true,
                  value: c.tab,
                  onChanged: c.showTab,
                  items: [
                    SegmentItem(
                      BrowserTab.tensors,
                      'Tensors',
                      key: const ValueKey('browser-tab-tensors'),
                    ),
                    SegmentItem(
                      BrowserTab.details,
                      'Format details',
                      key: const ValueKey('browser-tab-details'),
                    ),
                    SegmentItem(
                      BrowserTab.warnings,
                      'Warnings',
                      count: c.ir.warnings.length,
                      badgeColor: c.ir.warnings.isEmpty ? null : p.warn,
                      key: const ValueKey('browser-tab-warnings'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: MonoText(
                    [
                      for (final e in dtypes.take(6))
                        '${e.key} × ${formatCount(e.value)}',
                      if (dtypes.length > 6) '${dtypes.length - 6} more types',
                    ].join('   '),
                    size: 10.5,
                    color: p.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? _quantizationSummary() {
    final reported = c.ir.formatDetails['quantization_summary'];
    if (reported is Map && reported.isNotEmpty) {
      return reported.entries
          .take(8)
          .map((e) => '${e.key} × ${e.value}')
          .join(', ');
    }
    final count = c.catalog.quantizedCount;
    return count == 0 ? null : '${formatCount(count)} tensors';
  }

  Widget _chip(
    Pal p, {
    required Key key,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) => AppChip(
    key: key,
    label: label,
    selected: active,
    onTap: onTap,
    height: 32,
  );

  Widget _warnings(BuildContext context) {
    final p = context.pal;
    final warnings = c.ir.warnings;
    if (warnings.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topLeft,
          child: EmptyNote('No warnings were reported for this file.'),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: warnings.length,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 14, color: p.warn),
            const SizedBox(width: 8),
            Expanded(
              child: T(warnings[i], size: 12, color: p.text, maxLines: 10),
            ),
          ],
        ),
      ),
    );
  }

  // ---- tensor list --------------------------------------------------------

  Widget _tensors(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final p = context.pal;
      final tensor = c.selectedTensor;
      final wide = size.maxWidth >= _sideBySide;
      final detail = tensor == null
          ? null
          : TensorDetail(controller: c, tensor: tensor);
      if (!wide) {
        return detail ?? _listColumn(context);
      }
      final detailWidth = (size.maxWidth * 0.45).clamp(300.0, 520.0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _listColumn(context)),
          if (detail != null)
            SizedBox(
              width: detailWidth,
              child: DrawLeftBorder(
                color: p.border,
                child: ColoredBox(color: p.panel, child: detail),
              ),
            ),
        ],
      );
    },
  );

  Widget _dropdown<V>({
    required Key key,
    required V value,
    required List<(V, String)> items,
    required ValueChanged<V> onChanged,
  }) {
    return SizedBox(
      width: 140,
      child: DropdownField<V>(
        key: key,
        value: value,
        items: items,
        onChanged: onChanged,
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchField(
            fieldKey: const ValueKey('tensor-search'),
            controller: _search,
            hint: 'Search tensor names',
            onChanged: c.search,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _dropdown<String?>(
                key: const ValueKey('filter-dtype'),
                value: c.filter.dtype,
                items: [
                  (null, 'All types'),
                  for (final e in c.catalog.dtypeCounts) (e.key, e.key),
                ],
                onChanged: c.filterDtype,
              ),
              _dropdown<int?>(
                key: const ValueKey('filter-rank'),
                value: c.filter.rank,
                items: [
                  (null, 'Any rank'),
                  for (final rank in c.catalog.ranks)
                    (
                      rank,
                      rank == TensorFilter.maxRankChoice
                          ? 'Rank $rank+'
                          : 'Rank $rank',
                    ),
                ],
                onChanged: c.filterRank,
              ),
              _dropdown<SizeFilter>(
                key: const ValueKey('filter-size'),
                value: c.filter.size,
                items: [for (final s in SizeFilter.values) (s, s.label)],
                onChanged: c.filterSize,
              ),
              _dropdown<TensorSort>(
                key: const ValueKey('sort'),
                value: c.sort,
                items: [for (final s in TensorSort.values) (s, s.label)],
                onChanged: c.sortBy,
              ),
              IconBtn(
                key: const ValueKey('sort-direction'),
                tooltip: c.ascending ? 'Ascending' : 'Descending',
                icon: c.ascending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 28,
                onClick: c.toggleDirection,
              ),
              _chip(
                p,
                key: const ValueKey('view-grouped'),
                label: 'Group by name',
                active: c.grouped,
                onTap: () => c.setGrouped(!c.grouped),
              ),
              if (c.grouped) ...[
                IconBtn(
                  tooltip: 'Expand all groups',
                  icon: Icons.unfold_more_rounded,
                  size: 28,
                  onClick: () => c.expandAll(true),
                ),
                IconBtn(
                  tooltip: 'Collapse all groups',
                  icon: Icons.unfold_less_rounded,
                  size: 28,
                  onClick: () => c.expandAll(false),
                ),
              ],
              if (c.filter.isActive)
                Btn(
                  label: 'Clear filters',
                  height: 26,
                  outlined: true,
                  onClick: () {
                    _search.clear();
                    c.clearFilters();
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          T(
            c.filter.isActive
                ? '${formatCount(c.visible.length)} of '
                      '${formatCount(c.catalog.tensors.length)} tensors'
                : '${formatCount(c.visible.length)} tensors',
            key: const ValueKey('tensor-count'),
            size: 11,
            color: p.muted,
          ),
        ],
      ),
    );
  }

  Widget _listColumn(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(context),
        if (c.visible.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: T(
              c.catalog.tensors.isEmpty
                  ? 'This file lists no tensors.'
                  : 'No tensors match the search and filters.',
              size: 12,
              color: p.muted,
              maxLines: 3,
            ),
          )
        else
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _columns(context, size.maxWidth),
                  Expanded(
                    child: ListView.builder(
                      key: const ValueKey('tensor-list'),
                      itemExtent: _rowHeight,
                      itemCount: c.grouped ? c.rows.length : c.visible.length,
                      itemBuilder: (context, i) {
                        if (!c.grouped) {
                          final index = c.visible[i];
                          return _tensorRow(
                            context,
                            index,
                            c.catalog.tensors[index].name,
                            0,
                            size.maxWidth,
                          );
                        }
                        return switch (c.rows[i]) {
                          final GroupRow row => _groupRow(
                            context,
                            row,
                            size.maxWidth,
                          ),
                          TensorRow(:final index, :final label, :final depth) =>
                            _tensorRow(
                              context,
                              index,
                              label,
                              depth,
                              size.maxWidth,
                            ),
                        };
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// The header of the table: what each column is.
  Widget _columns(BuildContext context, double width) {
    final p = context.pal;
    TextStyle style() =>
        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.muted);
    Widget cell(String text, double w) => SizedBox(
      width: w,
      child: Text(text, textAlign: TextAlign.right, style: style()),
    );
    return Container(
      height: 30,
      margin: const EdgeInsets.fromLTRB(6, 0, 6, 2),
      padding: EdgeInsets.only(left: c.grouped ? 21 : 6, right: 6),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(kRadiusControl),
      ),
      child: Row(
        children: [
          Expanded(child: Text('Name', style: style())),
          const SizedBox(width: 8),
          cell('Type', 62),
          if (width >= 420) cell('Shape', 110),
          if (width >= 520) cell('Stored', 72),
        ],
      ),
    );
  }

  Widget _groupRow(BuildContext context, GroupRow row, double width) {
    final p = context.pal;
    return HoverBuilder(
      key: ValueKey('group-${row.path}'),
      cursor: SystemMouseCursors.click,
      onTap: () => c.toggleGroup(row.path),
      builder: (context, hovered) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: hovered ? p.hover : null,
          borderRadius: BorderRadius.circular(kRadiusControl),
        ),
        padding: EdgeInsets.only(left: 2 + row.depth * 14.0, right: 6),
        child: Row(
          children: [
            Icon(
              row.expanded
                  ? Icons.expand_more_rounded
                  : Icons.chevron_right_rounded,
              size: 15,
              color: p.muted,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: MonoText(
                row.label,
                size: 11.5,
                weight: FontWeight.w700,
                color: p.text,
              ),
            ),
            if (width >= 340)
              MonoText(
                '${formatCount(row.count)} · ${compactCount(row.parameters)}'
                ' params · ${formatBytes(row.bytes)}',
                size: 10.5,
                color: p.muted,
              ),
          ],
        ),
      ),
    );
  }

  Widget _tensorRow(
    BuildContext context,
    int index,
    String label,
    int depth,
    double width,
  ) {
    final p = context.pal;
    final tensor = c.catalog.tensors[index];
    final selected = c.selected == index;
    // The last part of a name matters most, so the prefix is cut first.
    final cut = label.lastIndexOf('.', label.lastIndexOf('.') - 1);
    final split = label.contains('.') && cut > 0 ? cut + 1 : 0;
    return HoverBuilder(
      key: ValueKey('tensor-${tensor.name}'),
      cursor: SystemMouseCursors.click,
      onTap: () => c.select(index),
      builder: (context, hovered) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? p.selected : (hovered ? p.hover : null),
          borderRadius: BorderRadius.circular(kRadiusControl),
        ),
        padding: EdgeInsets.only(
          left: c.grouped ? 21 + depth * 14.0 : 6,
          right: 6,
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  if (split > 0)
                    Flexible(
                      child: MonoText(
                        label.substring(0, split),
                        size: 11.5,
                        color: p.muted,
                      ),
                    ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: width * 0.45),
                    child: MonoText(
                      label.substring(split),
                      size: 11.5,
                      color: selected ? p.selectedText : p.text,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _cell(p, tensor.dtype, 62),
            if (width >= 420) _cell(p, _shape(tensor), 110),
            if (width >= 520)
              _cell(
                p,
                tensor.byteSize == null ? '–' : formatBytes(tensor.byteSize!),
                72,
              ),
          ],
        ),
      ),
    );
  }

  static String _shape(TensorInfo tensor) =>
      tensor.shape == null ? '?' : tensor.shape!.map((d) => d ?? '?').join('×');

  Widget _cell(Pal p, String text, double width) => SizedBox(
    width: width,
    child: Align(
      alignment: Alignment.centerRight,
      child: MonoText(text, size: 10.5, color: p.muted),
    ),
  );
}
