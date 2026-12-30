import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'image_analysis.dart';
import 'media_models.dart';

/// A picture that has been decoded.
class DecodedPicture {
  DecodedPicture(this.media, this.image, this.rgba);

  final MediaImage media;
  final ui.Image image;
  final Uint8List rgba;

  int get width => image.width;
  int get height => image.height;

  void dispose() => image.dispose();
}

/// The state of one open viewer: its picture, how it is turned, filtered and zoomed, what is under the pointer, and the
/// comparison with a picture from another viewer.
class MediaViewerController extends ChangeNotifier {
  MediaViewerController(this.source) : showBoxes = source.annotated {
    transform.addListener(notifyListeners);
    unawaited(_show());
  }

  static const minScale = 0.01;
  static const maxScale = 96.0;

  /// What this viewer was opened on.
  final MediaPicture source;

  // The picture.
  DecodedPicture? picture;
  ImageAnalysis? analysis;
  bool loading = false;
  String? problem;

  // How it is shown.
  ViewChannel channel = ViewChannel.rgb;
  double brightness = 0;
  double contrast = 1;
  bool invert = false;
  int quarterTurns = 0;
  bool flip = false;
  bool showBoxes;
  bool showLabels = true;
  bool showInfo = true;

  // Comparison with a picture of another viewer.
  bool compare = false;
  double split = 0.5;
  DecodedPicture? other;
  String? otherTitle;
  String? otherProblem;

  final transform = TransformationController();
  Size viewport = Size.zero;

  int _otherGeneration = 0;
  bool _disposed = false;

  /// The size the picture is laid out at: its pixels, turned.
  Size get displaySize {
    final p = picture;
    if (p == null) return Size.zero;
    return quarterTurns.isOdd
        ? Size(p.height.toDouble(), p.width.toDouble())
        : Size(p.width.toDouble(), p.height.toDouble());
  }

  /// How much it is zoomed: screen pixels to a pixel of the picture.
  // The x scale: the matrix keeps z at 1, so the largest scale on an axis would never be below 1.
  double get scale => transform.value.entry(0, 0).abs();

  bool get adjusted =>
      channel != ViewChannel.rgb || brightness != 0 || contrast != 1 || invert;

  List<double> get matrix => colorMatrix(
    channel: channel,
    brightness: brightness,
    contrast: contrast,
    invert: invert,
  );

  Future<void> _show() async {
    loading = true;
    problem = null;
    notifyListeners();
    try {
      final decoded = await _decode(await source.load());
      if (_disposed) {
        decoded.dispose();
        return;
      }
      picture = decoded;
      loading = false;
      notifyListeners();
      fit();
      unawaited(_analyse(decoded));
    } on Object {
      if (_disposed) return;
      problem = 'This picture could not be read.';
      loading = false;
      notifyListeners();
    }
  }

  Future<DecodedPicture> _decode(MediaImage media) async {
    final codec = await ui.instantiateImageCodec(media.bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final data = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    return DecodedPicture(
      media,
      frame.image,
      data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  Future<void> _analyse(DecodedPicture p) async {
    final rgba = p.rgba;
    final w = p.width, h = p.height;
    final found = await Isolate.run(() => analyseRgba(rgba, w, h));
    if (_disposed) return;
    analysis = found;
    notifyListeners();
  }

  // Comparison.

  /// Shows [media], named [title], beside this picture under the split. It is a picture of another viewer.
  Future<void> compareWith(String title, MediaImage media) async {
    final generation = ++_otherGeneration;
    compare = true;
    otherTitle = title;
    otherProblem = null;
    other?.dispose();
    other = null;
    notifyListeners();
    try {
      final decoded = await _decode(media);
      if (_disposed || generation != _otherGeneration) {
        decoded.dispose();
        return;
      }
      other = decoded;
    } on Object {
      if (_disposed || generation != _otherGeneration) return;
      otherProblem = 'The picture to compare with could not be read.';
    }
    notifyListeners();
  }

  void stopCompare() {
    _otherGeneration++;
    compare = false;
    other?.dispose();
    other = null;
    otherTitle = null;
    notifyListeners();
  }

  void setSplit(double value) {
    split = value.clamp(0.0, 1.0);
    notifyListeners();
  }

  // Looking.

  void setChannel(ViewChannel value) {
    channel = value;
    notifyListeners();
  }

  void setBrightness(double value) {
    brightness = value.clamp(-1.0, 1.0);
    notifyListeners();
  }

  void setContrast(double value) {
    contrast = value.clamp(0.0, 3.0);
    notifyListeners();
  }

  void setInvert(bool value) {
    invert = value;
    notifyListeners();
  }

  void resetAdjustments() {
    channel = ViewChannel.rgb;
    brightness = 0;
    contrast = 1;
    invert = false;
    notifyListeners();
  }

  void toggleBoxes() {
    showBoxes = !showBoxes;
    notifyListeners();
  }

  void toggleLabels() {
    showLabels = !showLabels;
    notifyListeners();
  }

  void toggleInfo() {
    showInfo = !showInfo;
    notifyListeners();
  }

  void rotate() {
    quarterTurns = (quarterTurns + 1) % 4;
    notifyListeners();
    fit();
  }

  void mirror() {
    flip = !flip;
    notifyListeners();
  }

  // Zoom.

  void setViewport(Size size) {
    if (size == viewport) return;
    final first = viewport == Size.zero;
    viewport = size;
    if (first) fit();
  }

  /// Fits the whole picture in the view, centred.
  void fit() {
    final size = displaySize;
    if (size.isEmpty || viewport.isEmpty) return;
    final s =
        (viewport.width / size.width < viewport.height / size.height
            ? viewport.width / size.width
            : viewport.height / size.height) *
        0.98;
    _place(s.clamp(minScale, maxScale));
  }

  /// One pixel of the picture to one of the screen.
  void actualSize() => _place(1);

  void _place(double s) {
    final size = displaySize;
    final dx = (viewport.width - size.width * s) / 2;
    final dy = (viewport.height - size.height * s) / 2;
    transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  /// Zooms by [factor] about [focus] (the middle of the view when none).
  void zoomBy(double factor, [Offset? focus]) {
    final current = scale;
    final target = (current * factor).clamp(minScale, maxScale);
    final f = target / current;
    final c = focus ?? Offset(viewport.width / 2, viewport.height / 2);
    transform.value =
        (Matrix4.identity()
          ..translateByDouble(c.dx, c.dy, 0, 1)
          ..scaleByDouble(f, f, 1, 1)
          ..translateByDouble(-c.dx, -c.dy, 0, 1)) *
        transform.value;
  }

  @override
  void dispose() {
    _disposed = true;
    picture?.dispose();
    other?.dispose();
    transform.removeListener(notifyListeners);
    transform.dispose();
    super.dispose();
  }
}
