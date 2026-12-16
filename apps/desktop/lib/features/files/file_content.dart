import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Limits that keep viewing a file cheap whatever its size.
abstract final class ViewLimits {
  /// Text beyond this many bytes is not read.
  static const maxTextBytes = 2 * 1024 * 1024;
  static const maxLines = 100000;

  /// Longer lines are cut for display (a minified file is one huge line).
  static const maxLineChars = 2000;

  /// Images up to this size are previewed.
  static const maxImageBytes = 25 * 1024 * 1024;

  /// A NUL byte in this many leading bytes means the file is not text.
  static const binarySniffBytes = 8192;
}

const imageExtensions = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

/// What viewing a file produced. Plain data, so it can cross isolates.
sealed class FileContent {
  const FileContent(this.path, this.sizeBytes);

  final String path;
  final int sizeBytes;
}

class TextFileContent extends FileContent {
  const TextFileContent(
    super.path,
    super.sizeBytes, {
    required this.lines,
    this.truncated = false,
    this.longLinesCut = false,
  });

  final List<String> lines;

  /// Only the start of the file is shown.
  final bool truncated;

  /// At least one line was cut to [ViewLimits.maxLineChars].
  final bool longLinesCut;
}

class ImageFileContent extends FileContent {
  const ImageFileContent(super.path, super.sizeBytes);
}

class BinaryFileContent extends FileContent {
  const BinaryFileContent(super.path, super.sizeBytes, this.reason);

  /// A short sentence for the user.
  final String reason;
}

/// The file could not be shown at all.
class FileReadFailure extends FileContent {
  const FileReadFailure(String path, this.message, {this.missing = false})
    : super(path, 0);

  final String message;

  /// The file does not exist (any more).
  final bool missing;
}

/// Arguments for [readFileForViewing]; a plain object so it can be sent to an
/// isolate.
class FileViewRequest {
  const FileViewRequest({required this.path, required this.rootPath});

  final String path;

  /// The project folder. Nothing outside it is read.
  final String rootPath;
}

/// Reads [path] for display. Read-only: the file is opened for reading and
/// never written, renamed or deleted. Never throws.
///
/// Only files inside the project folder are read, judged after resolving
/// symbolic links, so a link cannot lead out of the project.
FileContent readFileForViewing(FileViewRequest request) {
  try {
    final String real;
    final String root;
    try {
      real = File(request.path).resolveSymbolicLinksSync();
      root = Directory(request.rootPath).resolveSymbolicLinksSync();
    } on FileSystemException catch (error) {
      final gone = error.osError?.errorCode == 2; // ENOENT
      return FileReadFailure(
        request.path,
        gone
            ? 'This file no longer exists.'
            : 'This file cannot be opened (${_reason(error)}).',
        missing: gone,
      );
    }
    if (!p.isWithin(root, real)) {
      return FileReadFailure(
        request.path,
        'Only files inside the project folder can be shown.',
      );
    }
    if (FileSystemEntity.typeSync(real) != FileSystemEntityType.file) {
      return FileReadFailure(request.path, 'This is not a regular file.');
    }

    final file = File(real);
    final size = file.lengthSync();
    final extension = p.extension(real).toLowerCase();
    if (imageExtensions.contains(extension)) {
      return size <= ViewLimits.maxImageBytes
          ? ImageFileContent(request.path, size)
          : BinaryFileContent(
              request.path,
              size,
              'This image is too large to preview.',
            );
    }
    if (size == 0) return TextFileContent(request.path, 0, lines: const []);

    final truncated = size > ViewLimits.maxTextBytes;
    final bytes = _readPrefix(file, ViewLimits.maxTextBytes);
    final sniff = bytes.length < ViewLimits.binarySniffBytes
        ? bytes.length
        : ViewLimits.binarySniffBytes;
    for (var i = 0; i < sniff; i++) {
      if (bytes[i] == 0) {
        return BinaryFileContent(
          request.path,
          size,
          'This file contains binary data, not text.',
        );
      }
    }

    final text = _decode(bytes, mayEndMidCharacter: truncated);
    if (text == null) {
      return BinaryFileContent(
        request.path,
        size,
        'This file is not valid UTF-8 text.',
      );
    }
    return _toLines(request.path, size, text, truncated);
  } on FileSystemException catch (error) {
    return FileReadFailure(
      request.path,
      'This file cannot be read (${_reason(error)}).',
    );
  }
}

/// Runs [readFileForViewing] off the UI isolate.
Future<FileContent> readFileInBackground(FileViewRequest request) =>
    Isolate.run(() => readFileForViewing(request));

String _reason(FileSystemException error) {
  final code = error.osError?.errorCode;
  if (code == 13 || code == 1) return 'permission denied';
  return error.osError?.message.toLowerCase() ?? 'unknown error';
}

Uint8List _readPrefix(File file, int limit) {
  final handle = file.openSync();
  try {
    return handle.readSync(limit);
  } finally {
    handle.closeSync();
  }
}

/// Strict UTF-8. A cut-off file may end in half a character, so up to three
/// trailing bytes are dropped before giving up.
String? _decode(Uint8List bytes, {required bool mayEndMidCharacter}) {
  final attempts = mayEndMidCharacter ? 4 : 1;
  for (var drop = 0; drop < attempts && drop <= bytes.length; drop++) {
    try {
      final text = utf8.decode(
        Uint8List.sublistView(bytes, 0, bytes.length - drop),
      );
      // A byte-order mark is not part of the text.
      return text.startsWith('﻿') ? text.substring(1) : text;
    } on FormatException {
      continue;
    }
  }
  return null;
}

TextFileContent _toLines(String path, int size, String text, bool truncated) {
  final lines = <String>[];
  var longLines = false;
  var cutByLineLimit = false;
  var start = 0;
  final length = text.length;
  while (start <= length) {
    if (lines.length >= ViewLimits.maxLines) {
      cutByLineLimit = true;
      break;
    }
    var end = start;
    while (end < length) {
      final unit = text.codeUnitAt(end);
      if (unit == 0x0A || unit == 0x0D) break;
      end++;
    }
    var line = text.substring(start, end);
    if (line.length > ViewLimits.maxLineChars) {
      line = '${line.substring(0, ViewLimits.maxLineChars)}…';
      longLines = true;
    }
    lines.add(line);
    if (end >= length) break;
    // CRLF counts as one line break.
    start =
        text.codeUnitAt(end) == 0x0D &&
            end + 1 < length &&
            text.codeUnitAt(end + 1) == 0x0A
        ? end + 2
        : end + 1;
  }
  // A trailing newline does not start another, empty line.
  if (!cutByLineLimit &&
      lines.length > 1 &&
      lines.last.isEmpty &&
      text.endsWith('\n')) {
    lines.removeLast();
  }
  return TextFileContent(
    path,
    size,
    lines: lines,
    truncated: truncated || cutByLineLimit,
    longLinesCut: longLines,
  );
}
