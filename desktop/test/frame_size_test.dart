import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/frame_size.dart';

void main() {
  /// SOI, a 14-byte JFIF segment, then a baseline frame header.
  Uint8List jpeg({required int width, required int height}) =>
      Uint8List.fromList([
        0xFF, 0xD8, //
        0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00,
        0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
        0xFF, 0xC0, 0x00, 0x11, 0x08, height >> 8, height & 255, width >> 8,
        width & 255, 0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
      ]);

  test('the shape is read from the header', () {
    expect(frameAspect(jpeg(width: 1280, height: 720)), closeTo(16 / 9, 1e-9));
    expect(frameAspect(jpeg(width: 480, height: 640)), closeTo(0.75, 1e-9));
  });

  test('a PNG header is read too', () {
    final png = Uint8List(33)
      ..setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
      ..setAll(16, [0, 0, 0x05, 0, 0, 0, 0x02, 0xD0]); // 1280 x 720
    expect(frameAspect(png), closeTo(16 / 9, 1e-9));
  });

  test('anything else is not guessed at', () {
    expect(frameAspect(Uint8List(0)), isNull);
    expect(frameAspect(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])), isNull);
    expect(
      frameAspect(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 4])),
      isNull,
    );
  });
}
