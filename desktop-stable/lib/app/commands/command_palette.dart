import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/illustrations.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'app_command.dart';
import 'command_host.dart';
import 'native_menu_bar.dart';

/// One row of the palette: a command, or an extra such as a recent project.
class PaletteEntry {
  const PaletteEntry({
    required this.title,
    required this.category,
    required this.icon,
    required this.run,
    this.subtitle = '',
    this.shortcut,
  });

  final String title;
  final String subtitle;
  final String category;
  final IconData icon;
  final String? shortcut;
  final VoidCallback run;
}

/// Orders categories the way the menus do.
const _categoryOrder = [
  'File',
  'Go',
  'View',
  'Runtime',
  'Models',
  'Datasets',
  'Experiments',
  'Automations',
  'Notebooks',
  'Projects',
  'Help',
];

/// Fuzzy score of [query] against [text]; negative when it does not match.
/// Consecutive letters and word starts score higher.
int fuzzyScore(String query, String text) {
  if (query.isEmpty) return 0;
  final q = query.toLowerCase();
  final t = text.toLowerCase();
  var qi = 0;
  var score = 0;
  var last = -2;
  for (var i = 0; i < t.length && qi < q.length; i++) {
    if (t[i] != q[qi]) continue;
    score += i == last + 1 ? 6 : 1;
    if (i == 0 || ' /-_.:'.contains(t[i - 1])) score += 4;
    last = i;
    qi++;
  }
  return qi == q.length ? score - t.length ~/ 25 : -1;
}

/// Entries for every enabled palette command.
List<PaletteEntry> commandEntries(CommandHost host) => [
  for (final spec in kCommandSpecs)
    if (spec.inPalette && host.isEnabled(spec.id))
      PaletteEntry(
        title: spec.title,
        subtitle: spec.subtitle,
        category: spec.category,
        icon: spec.icon,
        shortcut: spec.shortcut?.label(isMac: isMacPlatform),
        run: () => host.run(spec.id),
      ),
];

/// Filters and ranks [entries] for [query]; with no query, groups them in
/// menu order.
List<PaletteEntry> rankEntries(List<PaletteEntry> entries, String query) {
  final text = query.trim();
  if (text.isEmpty) {
    int rank(String category) {
      final index = _categoryOrder.indexOf(category);
      return index < 0 ? _categoryOrder.length : index;
    }

    final order = [for (var i = 0; i < entries.length; i++) i]
      ..sort((a, b) {
        final byCategory = rank(entries[a].category)
            .compareTo(rank(entries[b].category));
        return byCategory != 0 ? byCategory : a.compareTo(b);
      });
    return [for (final i in order) entries[i]];
  }
  final scored = <(PaletteEntry, int)>[];
  for (final entry in entries) {
    // Titles weigh more than descriptions.
    final title = fuzzyScore(text, entry.title);
    final other = fuzzyScore(text, '${entry.category} ${entry.subtitle}');
    final score = title >= 0 ? title + 20 : other;
    if (score >= 0) scored.add((entry, score));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (entry, _) in scored) entry];
}

/// Shows the palette once; ignored while it is already open.
Future<void> showCommandPalette(
  BuildContext context,
  CommandHost host,
  List<PaletteEntry> Function() extras,
) async {
  if (host.paletteOpen) return;
  host.paletteOpen = true;
  try {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close command palette',
      barrierColor: Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 90),
      pageBuilder: (context, _, _) => CommandPalette(
        entries: [...commandEntries(host), ...host.paletteItems(), ...extras()],
      ),
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  } finally {
    host.paletteOpen = false;
  }
}

class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.entries});

  final List<PaletteEntry> entries;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  static const _rowHeight = 46.0;
  static const _listHeight = 380.0;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  int _selected = 0;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<PaletteEntry> get _results =>
      rankEntries(widget.entries, _controller.text);

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _selected = (_selected + delta + count) % count);
    final top = _selected * _rowHeight;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > offset + _listHeight) {
      _scroll.jumpTo(top + _rowHeight - _listHeight);
    }
  }

  void _run(PaletteEntry entry) {
    Navigator.of(context).pop();
    // After the dialog is gone, so the command may open its own dialog.
    Future.microtask(entry.run);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final results = _results;
    final selected = results.isEmpty
        ? 0
        : _selected.clamp(0, results.length - 1);

    return Align(
      alignment: const Alignment(0, -0.55),
      child: Material(
        color: Colors.transparent,
        child: Container(
          clipBehavior: Clip.antiAlias,
          width: 640,
          constraints: const BoxConstraints(maxWidth: 640),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: p.container,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1, results.length),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1, results.length),
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      Navigator.of(context).pop(),
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 16, color: p.muted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          autofocus: true,
                          style: TextStyle(fontSize: 14, color: p.text),
                          decoration: InputDecoration(
                            hintText: 'Type a command, project, or action…',
                            hintStyle: TextStyle(color: p.muted),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onChanged: (_) => setState(() => _selected = 0),
                          onSubmitted: (_) {
                            if (results.isNotEmpty) _run(results[selected]);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      _Chip(text: 'esc'),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.border),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: _listHeight),
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Illustration(
                              IllustrationKind.noResults,
                              size: 64,
                            ),
                            const SizedBox(height: 4),
                            T(
                              'No matching commands',
                              size: 12.5,
                              color: p.muted,
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        shrinkWrap: true,
                        itemExtent: _rowHeight,
                        itemCount: results.length,
                        itemBuilder: (context, index) => _Row(
                          entry: results[index],
                          selected: index == selected,
                          onHover: () => setState(() => _selected = index),
                          onTap: () => _run(results[index]),
                        ),
                      ),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small key or shortcut label.
class _Chip extends StatelessWidget {
  const _Chip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.border, width: 0.5),
      ),
      child: T(text, size: 10.5, color: p.muted, weight: FontWeight.w600),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.entry,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  final PaletteEntry entry;
  final bool selected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: ClickableNoRipple(
        onClick: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? p.selected : Colors.transparent,
            borderRadius: BorderRadius.circular(kRadiusControl),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Icon(entry.icon, size: 16, color: selected ? p.accent : p.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(
                      entry.title,
                      size: 13,
                      color: selected ? p.selectedText : p.text,
                      maxLines: 1,
                    ),
                    if (entry.subtitle.isNotEmpty)
                      T(entry.subtitle, size: 11, color: p.muted, maxLines: 1),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (entry.shortcut != null) ...[
                _Chip(text: entry.shortcut!),
                const SizedBox(width: 8),
              ],
              T(entry.category, size: 10.5, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}
