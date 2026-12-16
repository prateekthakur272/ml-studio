import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import '../../../app/app_services.dart';
import '../../../components/buttons.dart';
import '../../../components/layout.dart';
import '../../../components/text.dart';
import '../../../platform/platform.dart';
import '../../../theme/theme.dart';
import '../inspector_widgets.dart' show formatCount;
import 'tensor_data_source.dart';
import 'tensor_values_controller.dart';

const _cellWidth = 76.0;
const _rowHeight = 22.0;

/// Five significant digits on screen; copying keeps every digit.
String cellText(Object? value) {
  if (value is double && value.isFinite) {
    return value
        .toStringAsPrecision(5)
        .replaceAllMapped(RegExp(r'(\.\d*?)0+(?=e|$)'), (m) => m[1]!)
        .replaceFirst(RegExp(r'\.(?=e|$)'), '');
  }
  return TensorValuesController.formatValue(value);
}

/// Dimension controls and the values of the chosen window.
class TensorValuesView extends StatefulWidget {
  const TensorValuesView({
    super.key,
    required this.controller,
    this.height = 280,
  });

  final TensorValuesController controller;
  final double height;

  @override
  State<TensorValuesView> createState() => _TensorValuesViewState();
}

class _TensorValuesViewState extends State<TensorValuesView> {
  final _starts = <TextEditingController>[];
  final _lengths = <TextEditingController>[];
  final _horizontal = ScrollController();
  List<int> _syncedStarts = const [];
  List<int> _syncedLengths = const [];
  bool _copied = false;

  TensorValuesController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_changed);
    _rebuildFields();
  }

  @override
  void didUpdateWidget(TensorValuesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != c) {
      oldWidget.controller.removeListener(_changed);
      c.addListener(_changed);
      _rebuildFields();
    }
  }

  void _rebuildFields() {
    for (final field in [..._starts, ..._lengths]) {
      field.dispose();
    }
    _starts
      ..clear()
      ..addAll([for (final v in c.starts) TextEditingController(text: '$v')]);
    _lengths
      ..clear()
      ..addAll([for (final v in c.lengths) TextEditingController(text: '$v')]);
    _syncedStarts = c.starts;
    _syncedLengths = c.lengths;
    _copied = false;
  }

  void _changed() {
    // Paging moves the window; typed but unsent text is otherwise kept.
    if (!identical(_syncedStarts, c.starts) ||
        !identical(_syncedLengths, c.lengths)) {
      for (var i = 0; i < c.rank; i++) {
        _starts[i].text = '${c.starts[i]}';
        _lengths[i].text = '${c.lengths[i]}';
      }
      _syncedStarts = c.starts;
      _syncedLengths = c.lengths;
    }
    setState(() => _copied = false);
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    for (final field in [..._starts, ..._lengths]) {
      field.dispose();
    }
    _horizontal.dispose();
    super.dispose();
  }

  void _load() => c.request(
    [for (final f in _starts) int.tryParse(f.text.trim())],
    [for (final f in _lengths) int.tryParse(f.text.trim())],
  );

  Future<void> _copy() async {
    final services = context
        .getInheritedWidgetOfExactType<AppServicesScope>()
        ?.services;
    await (services?.copyText ?? copyToClipboard)(c.copyText());
    if (mounted) setState(() => _copied = true);
  }

  Widget _field(TextEditingController controller, Key key) => SizedBox(
    width: 58,
    child: CompactTextField(
      fieldKey: key,
      controller: controller,
      height: 28,
      onSubmitted: (_) => _load(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (c.isEmptyTensor) {
      return T('This tensor has no elements.', size: 11.5, color: p.muted);
    }
    final slice = c.slice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < c.rank; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 88,
                  child: T(
                    'dim $i of ${formatCount(c.shape[i])}',
                    size: 11,
                    color: p.muted,
                    maxLines: 1,
                  ),
                ),
                T('start', size: 11, color: p.muted),
                _field(_starts[i], ValueKey('slice-start-$i')),
                T('length', size: 11, color: p.muted),
                _field(_lengths[i], ValueKey('slice-length-$i')),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Btn(
              key: const ValueKey('load-values'),
              label: slice == null ? 'Show values' : 'Reload',
              icon: Icons.table_rows_rounded,
              height: 28,
              primary: slice == null,
              onClick: c.loading ? null : _load,
            ),
            if (slice != null && slice.values.isNotEmpty)
              Btn(
                key: const ValueKey('copy-values'),
                label: _copied ? 'Copied' : 'Copy values',
                icon: Icons.copy_rounded,
                height: 28,
                outlined: true,
                onClick: _copy,
              ),
          ],
        ),
        if (c.problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: T(problem, size: 11.5, color: p.warn, maxLines: 3),
          ),
        if (c.loading)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              key: const ValueKey('values-loading'),
              minHeight: 3,
              color: p.accent,
              backgroundColor: p.border,
            ),
          ),
        if (c.error case final error?) ...[
          const SizedBox(height: 8),
          TensorErrorBox(error: error),
        ],
        if (slice != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(
                label: slice.exact ? 'EXACT' : 'CONVERTED',
                color: slice.exact ? p.ok : p.warn,
              ),
              MonoText(
                '${slice.dtype} · [${slice.shape.join(', ')}] · '
                '${formatCount(slice.values.length)} values',
                size: 10.5,
                color: p.muted,
              ),
            ],
          ),
          if (slice.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: T(slice.note, size: 11, color: p.muted, maxLines: 4),
            ),
          if (c.rank > 0) _pager(p),
          const SizedBox(height: 6),
          if (c.tableColumns case final columns?)
            _table(p, columns)
          else
            _list(p),
        ],
      ],
    );
  }

  Widget _pager(Pal p) {
    final dims = c.rank == 1
        ? [(0, 'Values')]
        : [(c.rank - 2, 'Rows'), (c.rank - 1, 'Columns')];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        children: [
          for (final (dim, label) in dims)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconBtn(
                  key: ValueKey('page-back-$dim'),
                  tooltip: 'Previous ${label.toLowerCase()}',
                  icon: Icons.chevron_left_rounded,
                  size: 24,
                  onClick: !c.loading && c.canPage(dim, -1)
                      ? () => c.page(dim, -1)
                      : null,
                ),
                MonoText(
                  '$label ${formatCount(c.starts[dim])}–'
                  '${formatCount(c.starts[dim] + c.lengths[dim] - 1)}',
                  size: 10.5,
                  color: p.muted,
                ),
                IconBtn(
                  key: ValueKey('page-next-$dim'),
                  tooltip: 'Next ${label.toLowerCase()}',
                  icon: Icons.chevron_right_rounded,
                  size: 24,
                  onClick: !c.loading && c.canPage(dim, 1)
                      ? () => c.page(dim, 1)
                      : null,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _frame(Pal p, Key key, int rows, Widget child) => Container(
    key: key,
    height: (rows * _rowHeight + 22).clamp(0.0, widget.height),
    decoration: BoxDecoration(
      color: p.field,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: p.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _cell(Pal p, String text, {bool head = false, double? width}) =>
      SizedBox(
        width: width ?? _cellWidth,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: MonoText(text, size: 10.5, color: head ? p.muted : p.text),
        ),
      );

  Widget _table(Pal p, int columns) {
    final values = c.slice!.values;
    final rows = values.length ~/ columns;
    const header = 64.0;
    final rowStart = c.shownStarts[c.shownStarts.length - 2];
    final columnStart = c.shownStarts.last;
    return _frame(
      p,
      const ValueKey('values-table'),
      rows + 1,
      Scrollbar(
        controller: _horizontal,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: header + columns * _cellWidth,
            child: Column(
              children: [
                Row(
                  children: [
                    _cell(p, '', width: header),
                    for (var i = 0; i < columns; i++)
                      _cell(p, '${columnStart + i}', head: true),
                  ],
                ),
                Expanded(
                  child: ListView.builder(
                    // Room for the scrollbar under the last row.
                    padding: const EdgeInsets.only(bottom: 10),
                    itemExtent: _rowHeight,
                    itemCount: rows,
                    itemBuilder: (context, row) => Row(
                      children: [
                        _cell(
                          p,
                          '${rowStart + row}',
                          head: true,
                          width: header,
                        ),
                        for (var i = 0; i < columns; i++)
                          _cell(p, cellText(values[row * columns + i])),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(Pal p) {
    final values = c.slice!.values;
    return _frame(
      p,
      const ValueKey('values-list'),
      values.length,
      ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemExtent: _rowHeight,
        itemCount: values.length,
        itemBuilder: (context, i) => Row(
          children: [
            _cell(
              p,
              c.rank == 0 ? 'value' : '[${c.indexOf(i).join(', ')}]',
              head: true,
              width: 120,
            ),
            Expanded(
              child: MonoText(cellText(values[i]), size: 10.5, color: p.text),
            ),
          ],
        ),
      ),
    );
  }
}

/// A worker refusal or failure, with its reference for the log.
class TensorErrorBox extends StatelessWidget {
  const TensorErrorBox({super.key, required this.error});

  final AppError error;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: p.err.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: p.err.withValues(alpha: 0.35)),
      ),
      child: T(
        '${error.message} (ref ${error.diagnosticId})',
        size: 11.5,
        color: p.text,
        maxLines: 6,
      ),
    );
  }
}

/// The values viewer in a dialog, for tensors outside the Tensor Browser.
Future<void> showTensorValuesDialog(
  BuildContext context,
  TensorDataSource source,
  TensorInfo tensor,
) async {
  final shape = tensor.shape!.cast<int>();
  final controller = TensorValuesController(source, tensor.name, shape);
  await showDialog<void>(
    context: context,
    builder: (context) => ModalScaffold(
      title: 'Values of ${tensor.name}',
      width: 640,
      onClose: () => Navigator.pop(context),
      actions: [Btn(label: 'Close', onClick: () => Navigator.pop(context))],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoText(
            '${tensor.dtype} · ${tensor.shapeLabel}',
            size: 11,
            color: context.pal.muted,
          ),
          const SizedBox(height: 10),
          TensorValuesView(controller: controller),
        ],
      ),
    ),
  );
  // Disposed once the closing animation no longer shows it.
  WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
}
