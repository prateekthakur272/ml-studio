import 'dart:typed_data';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// The tab of a viewer: `media:` and the picture's key.
const mediaTabPrefix = 'media:';

/// A picture the viewer shows: its bytes (any format Flutter reads), what is drawn over it, and what is known of it.
class MediaImage {
  const MediaImage({
    required this.bytes,
    this.boxes = const [],
    this.info = const {},
    this.label,
  });

  final Uint8List bytes;

  /// Boxes in fractions of the picture (a dataset's labels, or what a model found).
  final List<DetectionBox> boxes;

  /// Facts to list, name and value, in order.
  final Map<String, String> info;

  /// The class or value the picture is labelled with.
  final String? label;
}

/// One picture to open in a viewer of its own. Opening several gives several viewers, each in its own tab.
class MediaPicture {
  const MediaPicture({
    required this.key,
    required this.title,
    required this.load,
    this.subtitle,
    this.annotated = true,
  });

  /// Names the viewer's tab: the same key is the same viewer, so a picture is never opened twice.
  final String key;
  final String title;

  /// Where it is from, such as a dataset and its split.
  final String? subtitle;

  /// Reads the picture when the viewer opens.
  final Future<MediaImage> Function() load;

  /// Whether it is first shown with its annotations (boxes) drawn on it.
  final bool annotated;
}

/// A picture open in a viewer, as another viewer can compare with it.
typedef OpenPicture = ({String title, MediaImage media});
