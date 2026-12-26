import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// How a detector's boxes are chosen and drawn. The worker sends every
/// candidate above [floor]; everything here is applied on this side, so a
/// change shows at once and, on the camera, from the next frame.
class DetectionSettings {
  /// What the worker is asked to send: the lowest threshold that can be chosen.
  static const floor = 0.01;

  double confidence = 0.25;

  /// Boxes of one class that overlap a better one by more than this are
  /// dropped (non-maximum suppression, as intersection over union).
  double overlap = 0.45;

  /// Let a box also suppress boxes of other classes.
  bool agnostic = false;
  int maxBoxes = 100;

  /// Class numbers to show; null shows every class.
  Set<int>? classes;

  bool showLabels = true;
  bool showScores = true;
  double lineWidth = 2.5;

  Map<String, Object?> toJson() => {
    'confidence': confidence,
    'overlap': overlap,
    'agnostic': agnostic,
    'max_boxes': maxBoxes,
    'classes': ?classes?.toList(),
    'show_labels': showLabels,
    'show_scores': showScores,
    'line_width': lineWidth,
  };

  /// Takes what [toJson] wrote, keeping the current value of anything missing
  /// or out of range, since the file can be edited by hand.
  void apply(Map<String, Object?> json) {
    double? fraction(String key, double low) {
      final v = json[key];
      return v is num && v >= low && v <= 1 ? v.toDouble() : null;
    }

    confidence = fraction('confidence', DetectionSettings.floor) ?? confidence;
    overlap = fraction('overlap', 0) ?? overlap;
    final most = json['max_boxes'];
    if (most is int && most >= 1 && most <= 300) maxBoxes = most;
    final width = json['line_width'];
    if (width is num && width >= 1 && width <= 6) lineWidth = width.toDouble();
    if (json['agnostic'] is bool) agnostic = json['agnostic']! as bool;
    if (json['show_labels'] is bool) showLabels = json['show_labels']! as bool;
    if (json['show_scores'] is bool) showScores = json['show_scores']! as bool;
    final only = json['classes'];
    if (only is List) {
      classes = {
        for (final c in only)
          if (c is int && c >= 0) c,
      };
      if (classes!.isEmpty) classes = null;
    }
  }

  bool get isDefault =>
      confidence == 0.25 &&
      overlap == 0.45 &&
      !agnostic &&
      maxBoxes == 100 &&
      classes == null &&
      showLabels &&
      showScores &&
      lineWidth == 2.5;

  void reset() {
    confidence = 0.25;
    overlap = 0.45;
    agnostic = false;
    maxBoxes = 100;
    classes = null;
    showLabels = true;
    showScores = true;
    lineWidth = 2.5;
  }

  /// The boxes to show: kept classes above the threshold, with overlaps
  /// removed when the worker left them in, at most [maxBoxes].
  List<DetectionBox> choose(Prediction prediction) {
    final wanted = [
      for (final box in prediction.boxes)
        if (box.score >= confidence &&
            (classes == null || classes!.contains(box.index)))
          box,
    ]..sort((a, b) => b.score.compareTo(a.score));
    if (!prediction.raw) {
      return wanted.length > maxBoxes ? wanted.sublist(0, maxBoxes) : wanted;
    }
    final kept = <DetectionBox>[];
    for (final box in wanted) {
      if (kept.length >= maxBoxes) break;
      final crowded = kept.any(
        (other) =>
            (agnostic || other.index == box.index) && iou(box, other) > overlap,
      );
      if (!crowded) kept.add(box);
    }
    return kept;
  }

  /// [prediction] with only the chosen boxes.
  Prediction shown(Prediction prediction) => prediction.isDetection
      ? prediction.withBoxes(choose(prediction))
      : prediction;

  /// The best score among boxes the threshold hides, to tell the user what to
  /// lower it to; null when it hides nothing.
  double? bestHidden(Prediction prediction) {
    double? best;
    for (final box in prediction.boxes) {
      if (box.score < confidence &&
          (classes == null || classes!.contains(box.index)) &&
          (best == null || box.score > best)) {
        best = box.score;
      }
    }
    return best;
  }
}

/// Intersection over union of two boxes. Boxes are fractions of the picture;
/// stretching an axis scales the overlap and the union alike, so the ratio is
/// the same as it would be in pixels.
double iou(DetectionBox a, DetectionBox b) {
  final width = _min(a.right, b.right) - _max(a.left, b.left);
  final height = _min(a.bottom, b.bottom) - _max(a.top, b.top);
  if (width <= 0 || height <= 0) return 0;
  final shared = width * height;
  final union = _area(a) + _area(b) - shared;
  return union <= 0 ? 0 : shared / union;
}

double _area(DetectionBox b) => (b.right - b.left) * (b.bottom - b.top);
double _min(double a, double b) => a < b ? a : b;
double _max(double a, double b) => a > b ? a : b;
