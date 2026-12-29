import 'package:material_ui/material_ui.dart';

import '../../components/text.dart';
import '../../theme/theme.dart';

/// Markdown as widgets: headings, paragraphs, lists, quotes, code blocks and
/// rules, with bold, italic and code inside the text. Links are shown as
/// their text. This is not all of Markdown: tables and HTML are shown as text.
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.source, {super.key});

  final String source;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final blocks = <Widget>[];
    final lines = source.replaceAll('\r\n', '\n').split('\n');
    var i = 0;
    final paragraph = <String>[];

    void flush() {
      if (paragraph.isEmpty) return;
      blocks.add(_text(p, paragraph.join(' '), 13.5));
      paragraph.clear();
    }

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        flush();
        final code = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          code.add(lines[i++]);
        }
        i++;
        blocks.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.border),
            ),
            child: MonoText(
              code.join('\n'),
              size: 12,
              maxLines: null,
              softWrap: true,
            ),
          ),
        );
        continue;
      }
      final heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
      if (heading != null) {
        flush();
        final level = heading.group(1)!.length;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: level <= 2 ? 8 : 4, bottom: 2),
            child: _text(
              p,
              heading.group(2)!,
              const [24.0, 20.0, 17.0, 15.0, 14.0, 13.0][level - 1],
              weight: FontWeight.w700,
            ),
          ),
        );
        i++;
        continue;
      }
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        flush();
        blocks.add(Divider(color: p.border, height: 16));
        i++;
        continue;
      }
      final item = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(.*)$').firstMatch(line);
      if (item != null) {
        flush();
        final depth = (item.group(1)!.length / 2).floor();
        final marker = RegExp(r'^\d').hasMatch(item.group(2)!)
            ? item.group(2)!
            : '•';
        blocks.add(
          Padding(
            padding: EdgeInsets.only(left: 6.0 + depth * 16, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: T(marker, size: 13.5, color: p.muted),
                ),
                Expanded(child: _text(p, item.group(3)!, 13.5)),
              ],
            ),
          ),
        );
        i++;
        continue;
      }
      if (trimmed.startsWith('>')) {
        flush();
        final quote = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quote.add(lines[i++].trim().replaceFirst(RegExp(r'^>\s?'), ''));
        }
        blocks.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: p.border, width: 3)),
            ),
            child: _text(p, quote.join(' '), 13.5, colour: p.muted),
          ),
        );
        continue;
      }
      if (trimmed.isEmpty) {
        flush();
      } else {
        paragraph.add(trimmed);
      }
      i++;
    }
    flush();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks.isEmpty ? [const SizedBox(height: 4)] : blocks,
    );
  }

  static Widget _text(
    Pal p,
    String text,
    double size, {
    FontWeight? weight,
    Color? colour,
  }) {
    final base = TextStyle(
      fontSize: size,
      color: colour ?? p.text,
      fontWeight: weight ?? FontWeight.w400,
      height: 1.45,
    );
    return SelectableText.rich(
      TextSpan(style: base, children: inline(p, text, base)),
    );
  }

  /// Bold, italic, code and links inside a line.
  static List<InlineSpan> inline(Pal p, String text, TextStyle base) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'`([^`]+)`|\*\*([^*]+)\*\*|__([^_]+)__|\*([^*\s][^*]*)\*|_([^_\s][^_]*)_|\[([^\]]+)\]\(([^)]+)\)',
    );
    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      last = m.end;
      if (m.group(1) != null) {
        spans.add(
          TextSpan(
            text: m.group(1),
            style: TextStyle(
              fontFamily: kMonoFontFamily,
              fontSize: (base.fontSize ?? 13) - 1,
              backgroundColor: p.field,
            ),
          ),
        );
      } else if (m.group(2) != null || m.group(3) != null) {
        spans.add(
          TextSpan(
            text: m.group(2) ?? m.group(3),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (m.group(4) != null || m.group(5) != null) {
        spans.add(
          TextSpan(
            text: m.group(4) ?? m.group(5),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: m.group(6),
            style: TextStyle(
              color: p.accent,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      }
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }
}
