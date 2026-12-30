import 'package:material_ui/material_ui.dart';

/// Canvas background behind editors. The IDE look keeps the canvas flat, so
/// this draws nothing; call sites stay as they are.
class DotPatternBackground extends StatelessWidget {
  const DotPatternBackground({
    super.key,
    this.spacing = 18.0,
    this.dotRadius = 1.0,
    this.dotColor,
    this.opacityMultiplier = 1.0,
  });

  final double spacing;
  final double dotRadius;
  final Color? dotColor;
  final double opacityMultiplier;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
