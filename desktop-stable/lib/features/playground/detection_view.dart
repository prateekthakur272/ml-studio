import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// An image with a detector's boxes drawn over it. The boxes are fractions of
/// the image, so they fit whatever size it is shown at.
class DetectionView extends StatelessWidget {
  const DetectionView({
    super.key,
    required this.jpeg,
    required this.boxes,
    required this.aspectRatio,
    this.showScores = true,
    this.showLabels = true,
    this.lineWidth = 2.5,
    this.imageKey,
  });

  final Uint8List jpeg;
  final List<DetectionBox> boxes;

  /// The image's width over its height.
  final double? aspectRatio;

  /// Off for labels a person made.
  final bool showScores;
  final bool showLabels;
  final double lineWidth;
  final Key? imageKey;

  @override
  Widget build(BuildContext context) {
    final image = Image.memory(
      jpeg,
      key: imageKey,
      gaplessPlayback: true,
      fit: BoxFit.fill,
    );
    return AspectRatio(
      aspectRatio: aspectRatio ?? 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          image,
          CustomPaint(
            painter: DetectionBoxPainter(
              boxes,
              showScores,
              showLabels,
              lineWidth,
            ),
          ),
        ],
      ),
    );
  }
}

class DetectionBoxPainter extends CustomPainter {
  const DetectionBoxPainter(
    this.boxes, [
    this.showScores = true,
    this.showLabels = true,
    this.lineWidth = 2.5,
    this.textScale = 1,
  ]);

  final bool showScores;
  final bool showLabels;
  final double lineWidth;

  /// How much to scale the labels by, for a picture drawn at other than its shown size (1 over the zoom keeps them
  /// the same size on screen).
  final double textScale;

  final List<DetectionBox> boxes;

  /// One hue per class, spread so that neighbouring ids look different.
  /// The golden angle keeps neighbouring class numbers far apart in hue.
  static Color colorOf(int classIndex) =>
      HSLColor.fromAHSL(1, (classIndex * 137.508) % 360, 0.72, 0.46).toColor();

  @override
  void paint(Canvas canvas, Size size) {
    for (final box in boxes) {
      final color = colorOf(box.index);
      final rect = Rect.fromLTRB(
        box.left * size.width,
        box.top * size.height,
        box.right * size.width,
        box.bottom * size.height,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lineWidth
          ..color = color,
      );
      if (!showLabels && !showScores) continue;
      final text = TextPainter(
        text: TextSpan(
          text: showLabels && showScores
              ? ' ${box.label} ${(box.score * 100).round()}% '
              : showLabels
              ? ' ${box.label} '
              : ' ${(box.score * 100).round()}% ',
          style: TextStyle(
            fontSize: 12.5 * textScale,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            backgroundColor: color,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width);
      // Above the box, or inside it when there is no room.
      final above = rect.top - text.height;
      text.paint(
        canvas,
        Offset(
          rect.left.clamp(0, size.width - text.width),
          above < 0 ? rect.top : above,
        ),
      );
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(DetectionBoxPainter old) =>
      old.boxes != boxes ||
      old.showLabels != showLabels ||
      old.showScores != showScores ||
      old.lineWidth != lineWidth ||
      old.textScale != textScale;
}
