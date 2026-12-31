import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The card of the catalogue: a tonal surface with a hairline and 12 px corners. [field] gives it the field tone and
/// 8 px corners, for a well that holds values or code; [outlined] false drops the hairline.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.constraints,
    this.alignment,
    this.clipBehavior = Clip.none,
    this.field = false,
    this.outlined = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final AlignmentGeometry? alignment;
  final Clip clipBehavior;
  final bool field;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: width,
      height: height,
      constraints: constraints,
      margin: margin,
      padding: padding,
      alignment: alignment,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: field ? p.field : p.panel,
        borderRadius: BorderRadius.circular(
          field ? kRadiusControl : kRadiusSurface,
        ),
        border: outlined ? Border.all(color: p.border) : null,
      ),
      child: child,
    );
  }
}
