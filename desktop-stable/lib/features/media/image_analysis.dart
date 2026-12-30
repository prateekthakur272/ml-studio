import 'dart:typed_data';

/// What the viewer works out from a picture's pixels, with no widgets in it.

/// How many pixels have each value of each channel, from 0 to 255, and the mean of each channel.
class ImageAnalysis {
  const ImageAnalysis({
    required this.width,
    required this.height,
    required this.red,
    required this.green,
    required this.blue,
    required this.luma,
    required this.mean,
    required this.hasAlpha,
  });

  final int width;
  final int height;
  final List<int> red, green, blue, luma;

  /// Mean red, green, blue and luma, from 0 to 255.
  final List<double> mean;

  /// Some pixel is not fully opaque.
  final bool hasAlpha;

  int get pixels => width * height;

  /// The tallest bar of one histogram, to scale it by.
  static int peak(List<int> bins) => bins.fold(0, (m, v) => v > m ? v : m);

  /// The brightness range actually used: the first and last luma values that have a pixel.
  (int, int) get lumaRange {
    var low = 0, high = 255;
    while (low < 255 && luma[low] == 0) {
      low++;
    }
    while (high > 0 && luma[high] == 0) {
      high--;
    }
    return (low, high);
  }
}

/// Luma of an sRGB colour (Rec. 709 weights), from 0 to 255.
int lumaOf(int r, int g, int b) =>
    (0.2126 * r + 0.7152 * g + 0.0722 * b).round();

/// Reads [rgba] (4 bytes a pixel, row after row) once.
ImageAnalysis analyseRgba(Uint8List rgba, int width, int height) {
  final red = List.filled(256, 0);
  final green = List.filled(256, 0);
  final blue = List.filled(256, 0);
  final luma = List.filled(256, 0);
  var sumR = 0, sumG = 0, sumB = 0, sumL = 0;
  var alpha = false;
  final count = width * height;
  for (var i = 0; i < count; i++) {
    final o = i * 4;
    final r = rgba[o], g = rgba[o + 1], b = rgba[o + 2];
    if (rgba[o + 3] != 255) alpha = true;
    final l = lumaOf(r, g, b);
    red[r]++;
    green[g]++;
    blue[b]++;
    luma[l]++;
    sumR += r;
    sumG += g;
    sumB += b;
    sumL += l;
  }
  double mean(int sum) => count == 0 ? 0 : sum / count;
  return ImageAnalysis(
    width: width,
    height: height,
    red: red,
    green: green,
    blue: blue,
    luma: luma,
    mean: [mean(sumR), mean(sumG), mean(sumB), mean(sumL)],
    hasAlpha: alpha,
  );
}

/// Which channel to look at.
enum ViewChannel {
  rgb('RGB'),
  red('R'),
  green('G'),
  blue('B'),
  luma('Luma');

  const ViewChannel(this.label);
  final String label;
}

/// The 4 x 5 matrix of a colour filter that shows [channel] (a single channel as grey), then raises the brightness by
/// [brightness] (−1 to 1, 0 leaves it), scales the contrast about mid-grey by [contrast] (1 leaves it) and, last,
/// inverts the colours when [invert]. Rows are red, green, blue, alpha, each as four factors and an offset (0 to 255).
List<double> colorMatrix({
  ViewChannel channel = ViewChannel.rgb,
  double brightness = 0,
  double contrast = 1,
  bool invert = false,
}) {
  // The channel, as a matrix of its own.
  List<List<double>> rows = switch (channel) {
    ViewChannel.rgb => [
      [1, 0, 0, 0, 0],
      [0, 1, 0, 0, 0],
      [0, 0, 1, 0, 0],
    ],
    ViewChannel.red => [
      for (var i = 0; i < 3; i++) [1, 0, 0, 0, 0],
    ],
    ViewChannel.green => [
      for (var i = 0; i < 3; i++) [0, 1, 0, 0, 0],
    ],
    ViewChannel.blue => [
      for (var i = 0; i < 3; i++) [0, 0, 1, 0, 0],
    ],
    ViewChannel.luma => [
      for (var i = 0; i < 3; i++) [0.2126, 0.7152, 0.0722, 0, 0],
    ],
  };
  // value * contrast + 255 * (0.5 * (1 - contrast) + brightness), then maybe 255 - value.
  final offset = 255 * (0.5 * (1 - contrast) + brightness);
  final flip = invert ? -1.0 : 1.0;
  final out = <double>[];
  for (final row in rows) {
    for (var i = 0; i < 4; i++) {
      out.add(row[i] * contrast * flip);
    }
    out.add(
      invert ? 255 - (row[4] * contrast + offset) : row[4] * contrast + offset,
    );
  }
  out.addAll([0, 0, 0, 1, 0]);
  return out;
}

/// Whether [m] leaves colours alone (so no filter is needed).
bool isIdentityMatrix(List<double> m) {
  const identity = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
  for (var i = 0; i < 20; i++) {
    if ((m[i] - identity[i]).abs() > 1e-9) return false;
  }
  return true;
}
