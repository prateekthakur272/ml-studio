import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'buttons.dart';
import 'layout.dart';
import 'modifiers.dart';
import 'text.dart';

enum _InspectorView { grid, json }

/// A single key/value row inside a collapsible [InspectorSectionData].
class InspectorEntry {
  const InspectorEntry({
    required this.label,
    required this.value,
    this.mono = true,
    this.badge,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool mono;
  final String? badge;
  final Color? valueColor;

  bool matches(String query) =>
      label.toLowerCase().contains(query) ||
      value.toLowerCase().contains(query) ||
      (badge?.toLowerCase().contains(query) ?? false);
}

/// Group of inspector entries rendered as a collapsible DevTools section.
class InspectorSectionData {
  const InspectorSectionData({
    required this.id,
    required this.title,
    this.entries = const [],
    this.trailingContent,
    this.badgeCount,
  });

  final String id;
  final String title;
  final List<InspectorEntry> entries;
  final Widget? trailingContent;
  final int? badgeCount;
}

/// Reusable IDE/DevTools inspector panel with two-column property grid and JSON views.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.sections,
    this.targetBadge,
    this.targetColor,
    this.summary,
    this.footer,
    this.onClose,
  });

  final List<InspectorSectionData> sections;
  final String? targetBadge;
  final Color? targetColor;
  final Widget? summary;
  final Widget? footer;
  final VoidCallback? onClose;

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends State<InspectorPanel> {
  final _search = TextEditingController();
  final Set<String> _collapsed = {};

  _InspectorView _view = _InspectorView.grid;
  String _query = '';
  bool _copiedJson = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<InspectorSectionData> _filteredSections() {
    if (_query.isEmpty) return widget.sections;
    final visible = <InspectorSectionData>[];
    for (final sec in widget.sections) {
      final matched = [
        for (final entry in sec.entries)
          if (entry.matches(_query)) entry,
      ];
      if (matched.isNotEmpty || sec.title.toLowerCase().contains(_query)) {
        visible.add(
          InspectorSectionData(
            id: sec.id,
            title: sec.title,
            entries: matched.isNotEmpty ? matched : sec.entries,
            trailingContent: matched.isNotEmpty ? null : sec.trailingContent,
            badgeCount: matched.isNotEmpty ? matched.length : sec.badgeCount,
          ),
        );
      }
    }
    return visible;
  }

  String _toPrettyJson(List<InspectorSectionData> sections) {
    final map = <String, Object?>{
      for (final sec in sections)
        sec.title: {for (final entry in sec.entries) entry.label: entry.value},
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  void _copyJson(String jsonText) {
    Clipboard.setData(ClipboardData(text: jsonText));
    setState(() => _copiedJson = true);
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copiedJson = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final visibleSections = _filteredSections();
    final allCollapsed =
        visibleSections.isNotEmpty &&
        visibleSections.every((s) => _collapsed.contains(s.id));

    return Container(
      color: p.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DrawBottomBorder(
            color: p.border,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 14, color: p.accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const T(
                            'Inspector',
                            size: 12.5,
                            weight: FontWeight.w600,
                          ),
                          if (widget.targetBadge case final badge?) ...[
                            const SizedBox(width: 7),
                            StatusPill(
                              label: badge,
                              color: widget.targetColor ?? p.accent,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _ViewModeToggle(
                    view: _view,
                    onChange: (next) => setState(() => _view = next),
                  ),
                  if (_view == _InspectorView.grid &&
                      visibleSections.length > 1 &&
                      _query.isEmpty) ...[
                    const SizedBox(width: 2),
                    IconBtn(
                      tooltip: allCollapsed ? 'Expand all' : 'Collapse all',
                      icon: allCollapsed
                          ? Icons.unfold_more_rounded
                          : Icons.unfold_less_rounded,
                      size: 24,
                      iconSize: 14,
                      onClick: () => setState(() {
                        if (allCollapsed) {
                          _collapsed.clear();
                        } else {
                          _collapsed.addAll(visibleSections.map((s) => s.id));
                        }
                      }),
                    ),
                  ],
                  if (widget.onClose != null) ...[
                    const SizedBox(width: 2),
                    IconBtn(
                      tooltip: 'Close inspector pane',
                      icon: Icons.close_rounded,
                      size: 24,
                      iconSize: 14,
                      onClick: widget.onClose,
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            child: Container(
              height: 26,
              decoration: BoxDecoration(
                color: p.field,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: _query.isNotEmpty
                      ? p.accent.withValues(alpha: 0.5)
                      : p.border,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 7),
                  Icon(Icons.search_rounded, size: 12.5, color: p.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      style: TextStyle(fontSize: 11.5, color: p.text),
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Filter properties…',
                        hintStyle: TextStyle(fontSize: 11.5, color: p.muted),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (_query.isNotEmpty)
                    IconBtn(
                      tooltip: 'Clear filter',
                      icon: Icons.close_rounded,
                      size: 20,
                      iconSize: 11,
                      onClick: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _view == _InspectorView.json
                ? _buildJsonView(context, visibleSections)
                : _buildGridView(context, visibleSections),
          ),
        ],
      ),
    );
  }

  Widget _buildGridView(
    BuildContext context,
    List<InspectorSectionData> visibleSections,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final keyWidth = (constraints.maxWidth * 0.34).clamp(72.0, 108.0);
        return ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            if (widget.summary case final summary? when _query.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: summary,
              ),
            if (visibleSections.isEmpty)
              _emptyMatch(context)
            else
              for (final sec in visibleSections)
                _InspectorAccordion(
                  section: sec,
                  keyWidth: keyWidth,
                  expanded: _query.isNotEmpty || !_collapsed.contains(sec.id),
                  onToggle: () => setState(() {
                    if (!_collapsed.remove(sec.id)) {
                      _collapsed.add(sec.id);
                    }
                  }),
                ),
            if (widget.footer case final footer? when _query.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                child: footer,
              ),
          ],
        );
      },
    );
  }

  Widget _buildJsonView(
    BuildContext context,
    List<InspectorSectionData> visibleSections,
  ) {
    final p = context.pal;
    if (visibleSections.isEmpty) return _emptyMatch(context);
    final rawJson = _toPrettyJson(visibleSections);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Container(
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.border, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DrawBottomBorder(
              color: p.border,
              child: Container(
                height: 28,
                color: p.sidebar,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(
                      Icons.data_object_rounded,
                      size: 12.5,
                      color: p.accent,
                    ),
                    const SizedBox(width: 6),
                    T(
                      'JSON',
                      size: 10.5,
                      weight: FontWeight.w700,
                      color: p.muted,
                    ),
                    const Spacer(),
                    IconBtn(
                      tooltip: _copiedJson ? 'Copied JSON' : 'Copy JSON',
                      icon: _copiedJson
                          ? Icons.check_rounded
                          : Icons.copy_all_rounded,
                      size: 20,
                      iconSize: 12,
                      color: _copiedJson ? p.ok : p.muted,
                      onClick: () => _copyJson(rawJson),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: SelectableText(
                  rawJson,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    height: 1.45,
                    color: p.text,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyMatch(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 20, color: p.muted),
            const SizedBox(height: 8),
            T(
              'No matching properties',
              size: 12,
              weight: FontWeight.w600,
              color: p.text,
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewModeToggle extends StatelessWidget {
  const _ViewModeToggle({required this.view, required this.onChange});

  final _InspectorView view;
  final ValueChanged<_InspectorView> onChange;

  @override
  Widget build(BuildContext context) {
    final isJson = view == _InspectorView.json;
    return IconBtn(
      tooltip: isJson ? 'Switch to property grid' : 'Switch to JSON view',
      icon: isJson ? Icons.table_rows_outlined : Icons.data_object_rounded,
      size: 24,
      iconSize: 13.5,
      active: isJson,
      onClick: () =>
          onChange(isJson ? _InspectorView.grid : _InspectorView.json),
    );
  }
}

/// Summary card shown at the top of the inspector for the selected target.
class InspectorTargetCard extends StatelessWidget {
  const InspectorTargetCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.accent,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? accent;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final tint = accent ?? p.accent;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: tint.withValues(alpha: 0.35)),
            ),
            child: Icon(icon, size: 14, color: tint),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                T(
                  title,
                  size: 12,
                  weight: FontWeight.w600,
                  color: p.text,
                  maxLines: 1,
                ),
                const SizedBox(height: 1),
                MonoText(subtitle, size: 10.5, color: p.muted, maxLines: 1),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 6), action!],
        ],
      ),
    );
  }
}

class _InspectorAccordion extends StatelessWidget {
  const _InspectorAccordion({
    required this.section,
    required this.keyWidth,
    required this.expanded,
    required this.onToggle,
  });

  final InspectorSectionData section;
  final double keyWidth;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final count = section.badgeCount ?? section.entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoverBuilder(
          cursor: SystemMouseCursors.click,
          onTap: onToggle,
          builder: (context, hovered) => Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: hovered ? p.hover : p.sidebar,
              border: Border(
                top: BorderSide(color: p.border, width: 1),
                bottom: BorderSide(color: p.border, width: 1),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_right_rounded,
                  size: 14,
                  color: p.muted,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: T(
                    section.title,
                    size: 10.5,
                    weight: FontWeight.w700,
                    letterSpacing: 0.65,
                    color: p.muted,
                    maxLines: 1,
                  ),
                ),
                if (count > 0) CountBadge(count: count),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          for (var i = 0; i < section.entries.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.border),
            _InspectorGridRow(
              entry: section.entries[i],
              keyWidth: keyWidth,
              striped: i.isOdd,
            ),
          ],
          if (section.trailingContent case final trailing?)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: trailing,
            ),
        ],
      ],
    );
  }
}

class _InspectorGridRow extends StatefulWidget {
  const _InspectorGridRow({
    required this.entry,
    required this.keyWidth,
    required this.striped,
  });

  final InspectorEntry entry;
  final double keyWidth;
  final bool striped;

  @override
  State<_InspectorGridRow> createState() => _InspectorGridRowState();
}

class _InspectorGridRowState extends State<_InspectorGridRow> {
  bool _copied = false;

  void _copyValue() {
    Clipboard.setData(ClipboardData(text: widget.entry.value));
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final e = widget.entry;
    return HoverBuilder(
      builder: (context, hovered) {
        final rowBg = hovered
            ? p.hover.withValues(alpha: 0.45)
            : (widget.striped ? p.panel : p.field);
        return Container(
          color: rowBg,
          constraints: const BoxConstraints(minHeight: 23),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Tooltip(
                  message: e.badge == null
                      ? e.label
                      : '${e.label} (${e.badge})',
                  child: Container(
                    width: widget.keyWidth,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: p.sidebar.withValues(alpha: 0.45),
                      border: Border(
                        right: BorderSide(color: p.border, width: 1),
                      ),
                    ),
                    alignment: Alignment.centerLeft,
                    child: T(
                      e.label,
                      size: 10.5,
                      weight: FontWeight.w500,
                      color: p.muted,
                      maxLines: 1,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(7, 3, 5, 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: e.mono
                                    ? MonoText(
                                        e.value,
                                        size: 10.5,
                                        color: e.valueColor ?? p.text,
                                        selectable: true,
                                        // A selectable text reserves every line it
                                        // may use, so it wraps instead of capping.
                                        maxLines: null,
                                        softWrap: true,
                                      )
                                    : T(
                                        e.value,
                                        size: 11,
                                        color: e.valueColor ?? p.text,
                                        maxLines: 2,
                                      ),
                              ),
                              if (e.badge case final badge?
                                  when badge.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                MonoText(badge, size: 9.5, color: p.accent),
                              ],
                            ],
                          ),
                        ),
                        if (hovered || _copied) ...[
                          const SizedBox(width: 3),
                          IconBtn(
                            tooltip: _copied ? 'Copied' : 'Copy value',
                            icon: _copied
                                ? Icons.check_rounded
                                : Icons.content_copy_rounded,
                            size: 16,
                            iconSize: 10,
                            color: _copied ? p.ok : p.muted,
                            onClick: _copyValue,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
