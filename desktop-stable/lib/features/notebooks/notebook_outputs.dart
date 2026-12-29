import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../components/text.dart';
import '../../theme/theme.dart';
import 'ansi_text.dart';
import 'markdown_view.dart';
import 'notebook_file.dart';

/// Past this many characters an output is cut, with a note: a thousand-line
/// print would make the page crawl.
const maxShownCharacters = 60000;

/// What a cell produced, as it would look in Jupyter.
class CellOutputs extends StatelessWidget {
  const CellOutputs(this.outputs, {super.key});

  final List<Json> outputs;

  @override
  Widget build(BuildContext context) {
    if (outputs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final output in outputs)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _one(context, output),
          ),
      ],
    );
  }

  Widget _one(BuildContext context, Json output) {
    final p = context.pal;
    switch (output['output_type']) {
      case 'stream':
        return _ansi(
          context,
          joinSource(output['text']),
          colour: output['name'] == 'stderr' ? p.err : null,
        );
      case 'error':
        final lines = [
          for (final line in output['traceback'] as List? ?? const []) '$line',
        ];
        return _ansi(
          context,
          lines.isEmpty
              ? '${output['ename']}: ${output['evalue']}'
              : lines.join('\n'),
        );
      case 'execute_result' || 'display_data':
        return _bundle(
          context,
          (output['data'] as Map?)?.cast<String, Object?>() ?? const {},
        );
    }
    return const SizedBox.shrink();
  }

  Widget _ansi(BuildContext context, String text, {Color? colour}) {
    final p = context.pal;
    var shown = text;
    var cut = 0;
    if (shown.length > maxShownCharacters) {
      cut = shown.length - maxShownCharacters;
      shown = shown.substring(0, maxShownCharacters);
    }
    final base = TextStyle(
      fontFamily: kMonoFontFamily,
      fontSize: 12,
      height: 1.4,
      color: colour ?? p.text,
    );
    return SelectableText.rich(
      TextSpan(
        style: base,
        children: [
          ...ansiSpans(shown, base, p),
          if (cut > 0)
            TextSpan(
              text: '\n… $cut more characters not shown',
              style: base.copyWith(color: p.muted, fontStyle: FontStyle.italic),
            ),
        ],
      ),
    );
  }

  Widget _bundle(BuildContext context, Json data) {
    final p = context.pal;
    for (final mime in const ['image/png', 'image/jpeg', 'image/gif']) {
      final encoded = mimeText(data, mime);
      if (encoded != null) {
        try {
          final Uint8List bytes = base64Decode(
            encoded.replaceAll(RegExp(r'\s'), ''),
          );
          return Align(
            alignment: Alignment.centerLeft,
            child: Image.memory(
              bytes,
              fit: BoxFit.scaleDown,
              errorBuilder: (_, _, _) =>
                  T('The image could not be shown.', size: 12, color: p.muted),
            ),
          );
        } on FormatException {
          break;
        }
      }
    }
    if (mimeText(data, 'text/markdown') case final markdown?) {
      return MarkdownView(markdown);
    }
    if (mimeText(data, 'text/plain') case final text?) {
      return _ansi(context, text);
    }
    if (data['application/json'] != null) {
      return _ansi(
        context,
        const JsonEncoder.withIndent('  ').convert(data['application/json']),
      );
    }
    if (mimeText(data, 'text/html') case final html?) {
      // No web view here: show what the HTML says, without its tags.
      return _ansi(
        context,
        html
            .replaceAll(RegExp(r'<(script|style)[\s\S]*?</\1>'), '')
            .replaceAll(RegExp(r'<br\s*/?>|</p>|</tr>|</div>'), '\n')
            .replaceAll(RegExp(r'</t[dh]>'), '\t')
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .replaceAll('&nbsp;', ' ')
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&amp;', '&')
            .trim(),
      );
    }
    final kinds = data.keys.join(', ');
    return T(
      'Output of type $kinds cannot be shown here.',
      size: 12,
      color: p.muted,
    );
  }
}
