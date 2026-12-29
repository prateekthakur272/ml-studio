import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';

const _keywords = {
  'False',
  'None',
  'True',
  'and',
  'as',
  'assert',
  'async',
  'await',
  'break',
  'class',
  'continue',
  'def',
  'del',
  'elif',
  'else',
  'except',
  'finally',
  'for',
  'from',
  'global',
  'if',
  'import',
  'in',
  'is',
  'lambda',
  'nonlocal',
  'not',
  'or',
  'pass',
  'raise',
  'return',
  'try',
  'while',
  'with',
  'yield',
  'match',
  'case',
}; // fmt: skip

final _token = RegExp(
  r'''(?<comment>#[^\n]*)'''
  r'''|(?<string>[rRbBuUfF]{0,2}(?:"""[\s\S]*?(?:"""|$)|\x27\x27\x27[\s\S]*?(?:\x27\x27\x27|$)|"(?:\\.|[^"\\\n])*"?|\x27(?:\\.|[^\x27\\\n])*\x27?))'''
  r'''|(?<number>\b\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?\b)'''
  r'''|(?<decorator>@[A-Za-z_][\w.]*)'''
  r'''|(?<word>[A-Za-z_]\w*)''',
);

/// A text box controller that colours Python as it is typed.
class PythonController extends TextEditingController {
  PythonController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final p = Pal.of(context);
    final base = style ?? const TextStyle();
    final spans = <TextSpan>[];
    var last = 0;
    var afterDef = false;
    for (final m in _token.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start), style: base));
      }
      last = m.end;
      final word = m.namedGroup('word');
      Color? colour;
      var bold = false;
      if (m.namedGroup('comment') != null) {
        colour = p.muted;
      } else if (m.namedGroup('string') != null) {
        colour = p.ok;
      } else if (m.namedGroup('number') != null) {
        colour = p.warn;
      } else if (m.namedGroup('decorator') != null) {
        colour = const Color(0xFFB36BD6);
      } else if (word != null) {
        if (_keywords.contains(word)) {
          colour = p.accent;
          bold = true;
          afterDef = word == 'def' || word == 'class';
        } else if (afterDef) {
          colour = const Color(0xFF2AA6B8);
          afterDef = false;
        }
      }
      if (word == null || !_keywords.contains(word)) {
        if (word != null) afterDef = false;
      }
      spans.add(
        TextSpan(
          text: m.group(0),
          style: colour == null
              ? base
              : base.copyWith(
                  color: colour,
                  fontWeight: bold ? FontWeight.w600 : null,
                ),
        ),
      );
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last), style: base));
    }
    return TextSpan(style: base, children: spans);
  }
}
