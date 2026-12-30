import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Desktop typography helper matching DevSpace's crisp text hierarchy.
class T extends StatelessWidget {
  const T(
    this.text, {
    super.key,
    this.size = 12.5,
    this.weight,
    this.color,
    this.maxLines,
    this.overflow = TextOverflow.ellipsis,
    this.italic = false,
    this.align,
    this.softWrap,
    this.letterSpacing,
  });

  final String text;
  final double size;
  final FontWeight? weight;
  final Color? color;
  final int? maxLines;
  final TextOverflow overflow;
  final bool italic;
  final TextAlign? align;
  final bool? softWrap;
  final double? letterSpacing;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Text(
      text,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: align,
      softWrap: softWrap ?? (maxLines == 1 ? false : null),
      style: TextStyle(
        fontSize: size,
        fontWeight: weight ?? FontWeight.w400,
        color: color ?? p.text,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        letterSpacing: letterSpacing,
        decoration: TextDecoration.none,
      ),
    );
  }
}

/// The font stack for code, paths and identifiers.
const kMonoFontFamily =
    'SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace';

/// Monospaced text helper for paths, tensor shapes, node IDs, and logs.
class MonoText extends StatelessWidget {
  const MonoText(
    this.text, {
    super.key,
    this.size = 12,
    this.color,
    this.weight,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.softWrap = false,
    this.selectable = false,
  });

  final String text;
  final double size;
  final Color? color;
  final FontWeight? weight;
  final int? maxLines;
  final TextOverflow overflow;
  final bool? softWrap;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final style = TextStyle(
      fontFamily: kMonoFontFamily,
      fontSize: size,
      fontWeight: weight ?? FontWeight.w400,
      color: color ?? p.text,
      decoration: TextDecoration.none,
    );
    if (selectable) {
      return SelectableText(text, maxLines: maxLines, style: style);
    }
    return Text(
      text,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      style: style,
    );
  }
}
