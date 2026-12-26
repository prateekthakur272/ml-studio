import 'dart:typed_data';

/// Width over height of a camera frame, read from its header without decoding
/// it: a JPEG (what the worker sends) or a PNG. Null for anything else.
double? frameAspect(Uint8List bytes) {
  if (bytes.length > 24 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    int u32(int at) =>
        (bytes[at] << 24) |
        (bytes[at + 1] << 16) |
        (bytes[at + 2] << 8) |
        bytes[at + 3];
    final width = u32(16), height = u32(20);
    return width > 0 && height > 0 ? width / height : null;
  }
  return _jpegAspect(bytes);
}

double? _jpegAspect(Uint8List bytes) {
  var i = 2;
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  while (i + 9 < bytes.length) {
    if (bytes[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = bytes[i + 1];
    // Fill bytes and markers that carry no length.
    if (marker == 0xFF ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD8)) {
      i += marker == 0xFF ? 1 : 2;
      continue;
    }
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    // Start of frame, other than the tables that share the range.
    final frame =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (frame) {
      final height = (bytes[i + 5] << 8) | bytes[i + 6];
      final width = (bytes[i + 7] << 8) | bytes[i + 8];
      return width > 0 && height > 0 ? width / height : null;
    }
    if (length < 2) return null;
    i += 2 + length;
  }
  return null;
}
