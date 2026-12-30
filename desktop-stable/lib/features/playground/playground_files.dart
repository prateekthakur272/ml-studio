import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'playground_options.dart';

/// Reads at most [maxBytes] of a file. Runs off the UI isolate.
typedef BoundedReader = Future<Uint8List> Function(String path, int maxBytes);

/// Reads a labels file (one label per line). Runs off the UI isolate.
typedef LabelsReader = Future<List<String>> Function(String path);

class _Outcome {
  const _Outcome({this.bytes, this.problem});
  final Uint8List? bytes;
  final String? problem;
}

String _mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

_Outcome _readBounded(String path, int maxBytes) {
  try {
    final file = File(path);
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.file) {
      return const _Outcome(problem: 'That is not a regular file.');
    }
    if (stat.size > maxBytes) {
      return _Outcome(
        problem:
            'The file is ${_mib(stat.size)} MiB; the limit is '
            '${_mib(maxBytes)} MiB.',
      );
    }
    final handle = file.openSync();
    try {
      // One byte more than the limit detects a file that grew meanwhile.
      final bytes = handle.readSync(maxBytes + 1);
      if (bytes.length > maxBytes) {
        return _Outcome(
          problem: 'The file is over the ${_mib(maxBytes)} MiB limit.',
        );
      }
      return _Outcome(bytes: bytes);
    } finally {
      handle.closeSync();
    }
  } on FileSystemException catch (error) {
    final code = error.osError?.errorCode;
    return _Outcome(
      problem: code == 13 || code == 1
          ? 'Permission to read the file was denied.'
          : 'The file could not be read.',
    );
  }
}

AppError _fileError(String problem) => AppError(
  ErrorCode.invalidRequest,
  problem,
  component: 'playground',
  recoverable: true,
);

Future<Uint8List> readBoundedInBackground(String path, int maxBytes) async {
  final outcome = await Isolate.run(() => _readBounded(path, maxBytes));
  if (outcome.bytes == null) throw _fileError(outcome.problem!);
  return outcome.bytes!;
}

Future<List<String>> readLabelsInBackground(String path) async {
  final outcome = await Isolate.run(
    () => _readBounded(path, PlaygroundLimits.maxLabelsBytes),
  );
  if (outcome.bytes == null) throw _fileError(outcome.problem!);
  final String text;
  try {
    text = utf8.decode(outcome.bytes!);
  } on FormatException {
    throw _fileError('The labels file is not UTF-8 text.');
  }
  final labels = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (labels.isEmpty) throw _fileError('The labels file is empty.');
  if (labels.length > PlaygroundLimits.maxLabels) {
    throw _fileError('The labels file has more than 100,000 lines.');
  }
  return labels;
}

/// Asks the user for a file; null when they cancel.
typedef FilePicker = Future<String?> Function();

class PlaygroundPickers {
  const PlaygroundPickers({
    this.pickFolder = _pickFolder,
    this.pickImage = _pickImage,
    this.pickLabels = _pickLabels,
    this.pickTokenizer = _pickTokenizer,
  });

  final FilePicker pickFolder;
  final FilePicker pickImage;
  final FilePicker pickLabels;
  final FilePicker pickTokenizer;
}

Future<String?> _pickImage() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Images',
      extensions: ['png', 'jpg', 'jpeg', 'bmp', 'gif', 'webp', 'tif', 'tiff'],
      uniformTypeIdentifiers: ['public.image'],
    ),
  ],
))?.path;

Future<String?> _pickLabels() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Labels (one per line)',
      extensions: ['txt'],
      uniformTypeIdentifiers: ['public.plain-text'],
    ),
  ],
))?.path;

Future<String?> _pickTokenizer() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Tokenizer (tokenizer.json)',
      extensions: ['json'],
      uniformTypeIdentifiers: ['public.json'],
    ),
  ],
))?.path;

Future<String?> _pickFolder() => getDirectoryPath();

/// A picture in a folder to be run, and the class its own folder names (null
/// for a picture lying directly in the chosen folder).
class PictureRef {
  const PictureRef(this.path, this.truth);

  final String path;
  final String? truth;
}

/// What a folder of pictures holds.
class PictureListing {
  const PictureListing({
    required this.pictures,
    required this.found,
    required this.classes,
    this.problem,
  });

  /// The pictures to run (a seeded shuffle of those found, cut to the limit).
  final List<PictureRef> pictures;

  /// Pictures in the folder altogether.
  final int found;

  /// Sub-folders that hold pictures; each is a class.
  final int classes;
  final String? problem;
}

const pictureExtensions = {
  'png',
  'jpg',
  'jpeg',
  'bmp',
  'gif',
  'webp',
  'tif',
  'tiff',
};

/// Lists the pictures of [folder]: those directly in it have no class, those
/// in a sub-folder take the sub-folder's name. Deeper folders are not read. A
/// seeded shuffle then the [limit] choose which are run, so a labelled folder
/// is not cut to its first classes.
typedef PictureLister = Future<PictureListing> Function(
  String folder,
  int limit,
);

PictureListing _list(String folder, int limit) {
  try {
    final root = Directory(folder);
    if (!root.existsSync()) {
      return const PictureListing(
        pictures: [],
        found: 0,
        classes: 0,
        problem: 'That folder does not exist.',
      );
    }
    final all = <PictureRef>[];
    final classes = <String>{};
    bool isPicture(String path) {
      final dot = path.lastIndexOf('.');
      return dot >= 0 &&
          pictureExtensions.contains(path.substring(dot + 1).toLowerCase());
    }

    String leaf(String path) =>
        path.split(Platform.pathSeparator).where((s) => s.isNotEmpty).last;
    for (final entry in root.listSync(followLinks: false)) {
      if (entry is File && isPicture(entry.path)) {
        all.add(PictureRef(entry.path, null));
      } else if (entry is Directory && !leaf(entry.path).startsWith('.')) {
        final name = leaf(entry.path);
        for (final inner in entry.listSync(followLinks: false)) {
          if (inner is File && isPicture(inner.path)) {
            all.add(PictureRef(inner.path, name));
            classes.add(name);
          }
        }
      }
    }
    all.sort((a, b) => a.path.compareTo(b.path));
    final shuffled = [...all]..shuffle(math.Random(1));
    return PictureListing(
      pictures: shuffled.take(limit).toList(),
      found: all.length,
      classes: classes.length,
    );
  } on FileSystemException {
    return const PictureListing(
      pictures: [],
      found: 0,
      classes: 0,
      problem: 'The folder could not be read.',
    );
  }
}

Future<PictureListing> listPicturesInBackground(String folder, int limit) =>
    Isolate.run(() => _list(folder, limit));
