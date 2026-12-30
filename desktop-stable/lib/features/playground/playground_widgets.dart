import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// Formats a number for tensor cards: short, with NaN and infinities named.
String fmtNum(double? v) {
  if (v == null) return '–';
  if (v.isNaN) return 'NaN';
  if (v.isInfinite) return v < 0 ? '-∞' : '∞';
  if (v == 0) return '0';
  final a = v.abs();
  if (a >= 1e6 || a < 1e-3) return v.toStringAsExponential(3);
  var s = v.toStringAsPrecision(5);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s;
}

String fmtValue(Object? v) => switch (v) {
  double d => fmtNum(d),
  int i => '$i',
  null => 'null',
  _ => '$v',
};

String fmtMs(double? ms) => ms == null
    ? '–'
    : ms >= 1000
    ? '${(ms / 1000).toStringAsFixed(2)} s'
    : '${ms.toStringAsFixed(ms >= 100 ? 0 : 1)} ms';

String fmtShape(List<Dim> shape) =>
    '[${shape.map((d) => d ?? '?').join(', ')}]';

String shortProvider(String p) => p.replaceAll('ExecutionProvider', '');

String modifierKeyLabel() =>
    defaultTargetPlatform == TargetPlatform.macOS ? '⌘↵' : 'Ctrl+Enter';

/// A titled group of controls in the input panel.
class PanelSection extends StatelessWidget {
  const PanelSection(this.title, {super.key, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: SectionTitle(title),
        ),
        ...children,
      ],
    ),
  );
}

/// A group of controls that shows one line about its settings until opened.
/// Starts open when [openAtStart] is true, as when something needs attention.
class FoldSection extends StatefulWidget {
  const FoldSection(
    this.title, {
    super.key,
    required this.summary,
    required this.children,
    this.openAtStart = false,
  });

  final String title;

  /// What the controls are set to, in a few words.
  final String summary;
  final List<Widget> children;
  final bool openAtStart;

  @override
  State<FoldSection> createState() => _FoldSectionState();
}

class _FoldSectionState extends State<FoldSection> {
  late bool _open = widget.openAtStart;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('fold-${widget.title}'),
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  Icon(
                    _open
                        ? Icons.expand_more_rounded
                        : Icons.chevron_right_rounded,
                    size: 16,
                    color: p.muted,
                  ),
                  const SizedBox(width: 4),
                  T(
                    widget.title,
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: p.muted,
                    letterSpacing: 0.7,
                  ),
                  if (!_open) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: T(
                        widget.summary,
                        size: 11.5,
                        color: p.muted,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_open) ...[const SizedBox(height: 6), ...widget.children],
        ],
      ),
    );
  }
}

/// A label above a control.
class Labeled extends StatelessWidget {
  const Labeled(this.label, this.child, {super.key, this.hint});

  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: T(label, size: 11.5, color: p.muted),
          ),
          child,
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: T(hint!, size: 11, color: p.muted, maxLines: 3),
            ),
        ],
      ),
    );
  }
}

/// A bordered text box that keeps its own controller in step with [value].
class LineField extends StatefulWidget {
  const LineField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.mono = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.enabled = true,
    this.width,
    this.autofocus = false,
    this.selectAll = false,
    this.onSubmitted,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final bool mono;
  final int minLines;
  final int maxLines;
  final bool enabled;
  final double? width;
  final bool autofocus;

  /// Starts with the whole text selected, so typing replaces it.
  final bool selectAll;
  final ValueChanged<String>? onSubmitted;

  @override
  State<LineField> createState() => _LineFieldState();
}

class _LineFieldState extends State<LineField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value)
        ..selection = widget.selectAll
            ? TextSelection(baseOffset: 0, extentOffset: widget.value.length)
            : const TextSelection.collapsed(offset: -1);

  @override
  void didUpdateWidget(LineField old) {
    super.didUpdateWidget(old);
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final multiline = widget.maxLines > 1;
    return Container(
      width: widget.width,
      constraints: BoxConstraints(minHeight: multiline ? 0 : 30),
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: multiline ? 7 : 0),
      decoration: BoxDecoration(
        color: widget.enabled ? p.field : p.field.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 1),
      ),
      alignment: multiline ? null : Alignment.centerLeft,
      child: TextField(
        controller: _controller,
        enabled: widget.enabled,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        autofocus: widget.autofocus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        cursorHeight: 14,
        cursorColor: p.accent,
        style: TextStyle(
          color: p.text,
          fontSize: 12.5,
          fontFamily: widget.mono ? kMonoFontFamily : null,
        ),
        decoration: InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: widget.hint,
          hintStyle: TextStyle(color: p.muted, fontSize: 12.5),
        ),
      ),
    );
  }
}

/// A bordered drop-down.
class DropdownField<V> extends StatelessWidget {
  const DropdownField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final V value;

  /// Value and label.
  final List<(V, String)> items;
  final ValueChanged<V>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 1),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<V>(
          isExpanded: true,
          isDense: true,
          dropdownColor: p.panel,
          iconSize: 16,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontSize: 12.5, color: p.text),
          value: value,
          items: [
            for (final (v, label) in items)
              DropdownMenuItem(
                value: v,
                child: T(label, size: 12.5, maxLines: 1),
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (v) {
                  if (v != null) onChanged!(v);
                },
        ),
      ),
    );
  }
}

class SegmentItem<V> {
  const SegmentItem(this.value, this.label, {this.icon, this.disabledReason});

  final V value;
  final String label;
  final IconData? icon;

  /// When non-null the segment is disabled, with this as the explanation.
  final String? disabledReason;
}

/// A flat segmented control.
class Segmented<V> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final List<SegmentItem<V>> items;
  final V value;
  final ValueChanged<V> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (final item in items) _segment(context, item)],
      ),
    );
  }

  Widget _segment(BuildContext context, SegmentItem<V> item) {
    final p = context.pal;
    final selected = item.value == value;
    final enabled = item.disabledReason == null;
    Widget segment = HoverBuilder(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
      onTap: enabled ? () => onChanged(item.value) : null,
      builder: (context, hovered) {
        final fg = !enabled
            ? p.muted.withValues(alpha: 0.5)
            : selected
            ? p.accent
            : (hovered ? p.text : p.muted);
        return Container(
          height: compact ? 24 : 28,
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12),
          decoration: BoxDecoration(
            color: selected
                ? p.accent.withValues(alpha: 0.14)
                : (hovered && enabled ? p.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.icon != null) ...[
                Icon(item.icon, size: 14, color: fg),
                const SizedBox(width: 6),
              ],
              T(
                item.label,
                size: 12,
                weight: selected ? FontWeight.w600 : FontWeight.w500,
                color: fg,
                maxLines: 1,
              ),
            ],
          ),
        );
      },
    );
    if (!enabled) {
      segment = Tooltip(message: item.disabledReason!, child: segment);
    }
    return segment;
  }
}

/// A check box with a label.
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.bottom = 8,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// A line under the label that says what it does.
  final String? subtitle;

  /// Room left under the row.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onChanged != null;
    return HoverBuilder(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onTap: enabled ? () => onChanged!(!value) : null,
      builder: (context, _) => Semantics(
        label: label,
        checked: value,
        enabled: enabled,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Row(
            crossAxisAlignment: subtitle == null
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: subtitle == null ? 0 : 1),
                child: Icon(
                  value
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 17,
                  color: value && enabled
                      ? p.accent
                      : p.muted.withValues(alpha: enabled ? 1 : 0.5),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      label,
                      size: 12.5,
                      color: enabled ? p.text : p.muted,
                      maxLines: 2,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      T(
                        subtitle!,
                        size: 11.5,
                        color: p.muted,
                        maxLines: 4,
                        overflow: TextOverflow.visible,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum NoteKind { info, warning, error }

/// A plain sentence in a tinted box, for notes, warnings and problems.
class NoteBox extends StatelessWidget {
  const NoteBox(this.text, {super.key, this.kind = NoteKind.info, this.icon});

  final String text;
  final NoteKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = switch (kind) {
      NoteKind.info => p.accent,
      NoteKind.warning => p.warn,
      NoteKind.error => p.err,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              icon ??
                  switch (kind) {
                    NoteKind.info => Icons.info_outline_rounded,
                    NoteKind.warning => Icons.warning_amber_rounded,
                    NoteKind.error => Icons.error_outline_rounded,
                  },
              size: 14,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: T(text, size: 12, maxLines: 8)),
        ],
      ),
    );
  }
}

/// A flat bordered card.
class PanelCard extends StatelessWidget {
  const PanelCard({super.key, required this.child, this.padding = 12});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 1),
      ),
      child: child,
    );
  }
}

/// A score from 0 to 1 as a bar with its percentage.
class ScoreBar extends StatelessWidget {
  const ScoreBar({super.key, required this.score, this.highlight = false});

  final double score;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fraction = score.isFinite ? score.clamp(0.0, 1.0) : 0.0;
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 7,
            decoration: BoxDecoration(
              color: p.border.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(4),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: fraction,
              child: Container(
                decoration: BoxDecoration(
                  color: highlight ? p.accent : p.accent.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 46,
          child: MonoText(
            score.isFinite
                ? '${(score * 100).toStringAsFixed(1)}%'
                : fmtNum(score),
            size: 11.5,
            color: highlight ? p.text : p.muted,
          ),
        ),
      ],
    );
  }
}

/// The ranked classes of one prediction, with score bars.
class TopKList extends StatelessWidget {
  const TopKList({super.key, required this.prediction});

  final Prediction prediction;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < prediction.topK.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: MonoText('${i + 1}', size: 11, color: p.muted),
                ),
                Expanded(
                  flex: 5,
                  child: Row(
                    children: [
                      Flexible(
                        child: T(
                          prediction.topK[i].label ??
                              'class ${prediction.topK[i].index}',
                          size: 12.5,
                          weight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                          maxLines: 1,
                        ),
                      ),
                      if (prediction.topK[i].label != null) ...[
                        const SizedBox(width: 6),
                        MonoText(
                          '#${prediction.topK[i].index}',
                          size: 10.5,
                          color: p.muted,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: ScoreBar(
                    score: prediction.topK[i].score,
                    highlight: i == 0,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
