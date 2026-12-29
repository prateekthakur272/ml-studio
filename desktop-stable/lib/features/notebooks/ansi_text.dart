import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';

final _sgr = RegExp('\u001b\\[([0-9;]*)m');
// Every escape but the colour one, which ends in `m`.
final _otherEscape = RegExp('\u001b\\[[0-9;?]*[A-Za-ln-z]');

/// Removes colour codes, for text that is copied or measured.
String stripAnsi(String text) =>
    text.replaceAll(_sgr, '').replaceAll(_otherEscape, '');

/// [text] with its terminal colours as spans. Kernels colour tracebacks and
/// progress bars; the other escape codes (moving the cursor...) are dropped.
List<TextSpan> ansiSpans(String text, TextStyle base, Pal p) {
  Color? colour(int code) => switch (code) {
    30 || 90 => p.muted,
    31 || 91 => p.err,
    32 || 92 => p.ok,
    33 || 93 => p.warn,
    34 || 94 => p.accent,
    35 || 95 => const Color(0xFFB36BD6),
    36 || 96 => const Color(0xFF2AA6B8),
    37 || 97 => p.text,
    _ => null,
  };

  final cleaned = text.replaceAll(_otherEscape, '');
  final spans = <TextSpan>[];
  var style = base;
  var last = 0;
  for (final match in _sgr.allMatches(cleaned)) {
    if (match.start > last) {
      spans.add(
        TextSpan(text: cleaned.substring(last, match.start), style: style),
      );
    }
    last = match.end;
    final codes = (match.group(1) ?? '')
        .split(';')
        .map((c) => int.tryParse(c) ?? 0)
        .toList();
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      if (code == 0) {
        style = base;
      } else if (code == 1) {
        style = style.copyWith(fontWeight: FontWeight.w700);
      } else if (code == 39) {
        style = style.copyWith(color: base.color);
      } else if (code == 38 || code == 48) {
        // 256-colour and true-colour: skip the parameters, keep the text readable.
        i += codes.length > i + 1 && codes[i + 1] == 5 ? 2 : 4;
      } else if (colour(code) case final c?) {
        style = style.copyWith(color: c);
      }
    }
  }
  if (last < cleaned.length) {
    spans.add(TextSpan(text: cleaned.substring(last), style: style));
  }
  return spans;
}
