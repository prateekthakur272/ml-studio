import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/media/image_analysis.dart';

Uint8List pixels(List<(int, int, int, int)> list) => Uint8List.fromList([
  for (final p in list) ...[p.$1, p.$2, p.$3, p.$4],
]);

void main() {
  group('analyseRgba', () {
    test('counts every pixel in each channel and the mean', () {
      // Two pixels: pure red and pure white.
      final a = analyseRgba(
        pixels([(255, 0, 0, 255), (255, 255, 255, 255)]),
        2,
        1,
      );
      expect(a.pixels, 2);
      expect(a.red[255], 2);
      expect(a.green[0], 1);
      expect(a.green[255], 1);
      expect(a.blue[0], 1);
      expect(a.mean[0], 255);
      expect(a.mean[1], 127.5);
      expect(a.hasAlpha, isFalse);
      expect(a.red.reduce((x, y) => x + y), 2);
    });

    test('luma uses the usual weights and the range names the used values', () {
      final a = analyseRgba(
        pixels([(0, 0, 0, 255), (255, 255, 255, 255), (0, 255, 0, 255)]),
        3,
        1,
      );
      expect(lumaOf(255, 255, 255), 255);
      expect(lumaOf(0, 255, 0), 182);
      expect(a.luma[0], 1);
      expect(a.luma[182], 1);
      expect(a.lumaRange, (0, 255));
      final dark = analyseRgba(
        pixels([(10, 10, 10, 255), (30, 30, 30, 255)]),
        2,
        1,
      );
      expect(dark.lumaRange, (10, 30));
    });

    test('a pixel that is not opaque is noticed', () {
      final a = analyseRgba(pixels([(1, 2, 3, 128)]), 1, 1);
      expect(a.hasAlpha, isTrue);
    });

    test('an empty picture has nothing to divide by', () {
      final a = analyseRgba(Uint8List(0), 0, 0);
      expect(a.pixels, 0);
      expect(a.mean, [0, 0, 0, 0]);
    });
  });

  group('colorMatrix', () {
    test('as it is, colours are left alone', () {
      expect(isIdentityMatrix(colorMatrix()), isTrue);
    });

    List<double> apply(List<double> m, double r, double g, double b) => [
      for (var row = 0; row < 3; row++)
        (m[row * 5] * r +
                m[row * 5 + 1] * g +
                m[row * 5 + 2] * b +
                m[row * 5 + 4])
            .clamp(0, 255)
            .toDouble(),
    ];

    test('one channel is shown as grey', () {
      expect(apply(colorMatrix(channel: ViewChannel.red), 200, 100, 50), [
        200,
        200,
        200,
      ]);
      expect(apply(colorMatrix(channel: ViewChannel.blue), 200, 100, 50), [
        50,
        50,
        50,
      ]);
      final luma = apply(colorMatrix(channel: ViewChannel.luma), 255, 255, 255);
      expect(luma[0], closeTo(255, 1e-6));
    });

    test('brightness shifts and contrast spreads about mid-grey', () {
      expect(
        apply(colorMatrix(brightness: 0.1), 100, 100, 100)[0],
        closeTo(125.5, 1e-6),
      );
      // Contrast 2: 127.5 stays, 100 goes to 72.5.
      final c = colorMatrix(contrast: 2);
      expect(apply(c, 127.5, 127.5, 127.5)[0], closeTo(127.5, 1e-6));
      expect(apply(c, 100, 100, 100)[0], closeTo(72.5, 1e-6));
      // Contrast 0 is flat mid-grey.
      expect(
        apply(colorMatrix(contrast: 0), 10, 200, 90)[1],
        closeTo(127.5, 1e-6),
      );
    });

    test('inverting turns black to white and back', () {
      final m = colorMatrix(invert: true);
      expect(apply(m, 0, 0, 0), [255, 255, 255]);
      expect(apply(m, 255, 255, 255), [0, 0, 0]);
      expect(apply(m, 100, 150, 200), [155, 105, 55]);
    });

    test('alpha is never touched and the matrix has 20 numbers', () {
      final m = colorMatrix(
        channel: ViewChannel.green,
        brightness: 0.3,
        contrast: 1.4,
        invert: true,
      );
      expect(m, hasLength(20));
      expect(m.sublist(15), [0, 0, 0, 1, 0]);
    });
  });
}
