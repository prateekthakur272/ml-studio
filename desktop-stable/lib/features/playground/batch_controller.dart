import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'batch_metrics.dart';
import 'playground_controller.dart';
import 'playground_files.dart';
import 'playground_options.dart';

/// How a picture of the batch turned out, with what the model returned in
/// full (the top few answers) so a row can be opened.
class BatchItem {
  BatchItem(this.picture);

  final PictureRef picture;
  BatchOutcome? outcome;

  /// Boxes found by a detector.
  List<DetectionBox> boxes = const [];
}

/// Runs a folder of pictures through the model, one after another, and
/// scores the answers against the folders' names.
class BatchController extends ChangeNotifier {
  BatchController(this.owner);

  final PlaygroundController owner;

  static const maxLimit = 5000;

  String? folder;
  String limit = '200';

  bool listing = false;
  PictureListing? found;

  bool running = false;
  final List<BatchItem> items = [];
  BatchReport? report;
  DateTime? startedAt;
  Duration? took;

  /// A line about the last action, such as a cancelled batch.
  String? notice;

  int _generation = 0;
  Completer<void>? _cancel;
  bool _disposed = false;

  int? get _limit {
    final n = int.tryParse(limit.trim());
    return n == null || n < 1 || n > maxLimit ? null : n;
  }

  int get done => items.where((i) => i.outcome != null).length;

  /// Whether the model reads these pictures as boxes rather than classes.
  bool get detecting => items.any((i) => (i.outcome?.boxes ?? -1) >= 0);

  Future<void> chooseFolder(String path) async {
    if (running) return;
    folder = path;
    await _relist();
  }

  void setLimit(String value) {
    limit = value;
    _notify();
  }

  /// Lists the folder again (after the limit changed, say).
  Future<void> relist() => _relist();

  Future<void> _relist() async {
    final path = folder;
    final n = _limit;
    if (path == null || n == null) return;
    final generation = ++_generation;
    listing = true;
    found = null;
    items.clear();
    report = null;
    notice = null;
    _notify();
    final listed = await owner.listPictures(path, n);
    if (_disposed || generation != _generation) return;
    found = listed;
    listing = false;
    items.addAll(listed.pictures.map(BatchItem.new));
    _notify();
  }

  /// Why a batch cannot start; null when it can.
  String? get blocker {
    if (owner.mode != PlaygroundMode.image) {
      return 'A batch feeds pictures. Choose Vision above.';
    }
    if (owner.unavailableReason(PlaygroundMode.image) case final reason?) {
      return reason;
    }
    if (_limit == null) {
      return 'Pictures to run: a whole number from 1 to $maxLimit.';
    }
    if (folder == null) return 'Choose a folder of pictures.';
    if (listing) return 'Reading the folder…';
    final listed = found;
    if (listed == null) return 'The folder has not been read.';
    if (listed.problem != null) return listed.problem;
    if (listed.pictures.isEmpty) {
      return 'The folder holds no pictures (png, jpg, bmp, gif, webp, tif).';
    }
    return owner.imageOptions.validate(owner.signature!.image!);
  }

  Future<void> start() async {
    if (running || blocker != null) return;
    final generation = ++_generation;
    final cancel = _cancel = Completer<void>();
    final options = owner.buildOptions();
    final provider = owner.provider;
    for (final item in items) {
      item.outcome = null;
      item.boxes = const [];
    }
    running = true;
    report = null;
    notice = null;
    startedAt = DateTime.now();
    took = null;
    _notify();
    var sinceReport = 0;
    for (final item in items) {
      if (_disposed || generation != _generation) return;
      await _one(item, generation, options, provider, cancel.future);
      if (++sinceReport >= 10) {
        sinceReport = 0;
        report = scoreBatch(_outcomes());
      }
      _notify();
    }
    if (_disposed || generation != _generation) return;
    running = false;
    _cancel = null;
    took = DateTime.now().difference(startedAt!);
    report = scoreBatch(_outcomes());
    _notify();
  }

  List<BatchOutcome> _outcomes() => [for (final i in items) ?i.outcome];

  Future<void> _one(
    BatchItem item,
    int generation,
    Map<String, Object?> options,
    String provider,
    Future<void> cancel,
  ) async {
    final path = item.picture.path;
    try {
      final bytes = await owner.readBytes(path, PlaygroundLimits.maxImageBytes);
      if (_disposed || generation != _generation) return;
      final result = await owner.backend.run(
        owner.modelPath,
        PlaygroundMode.image.wire,
        options,
        image: bytes,
        provider: provider,
        cancelWhen: cancel,
      );
      if (_disposed || generation != _generation) return;
      item.outcome = _read(item.picture, result, item);
    } on Object catch (failure) {
      if (_disposed || generation != _generation) return;
      final error = owner.failureOf(failure, 'The picture could not be run.');
      item.outcome = BatchOutcome(
        path: path,
        truth: item.picture.truth,
        error: error.message,
      );
    }
  }

  BatchOutcome _read(
    PictureRef picture,
    InferenceResult result,
    BatchItem item,
  ) {
    final top = result.predictions.firstOrNull;
    if (top != null && top.isDetection) {
      final shown = owner.detection.shown(top);
      item.boxes = shown.boxes;
      return BatchOutcome(
        path: picture.path,
        truth: picture.truth,
        totalMs: result.timings.total,
        boxes: shown.boxes.length,
      );
    }
    return BatchOutcome(
      path: picture.path,
      truth: picture.truth,
      ranked: [
        for (final e in top?.topK ?? const <TopKEntry>[])
          e.label ?? 'class ${e.index}',
      ],
      scores: [for (final e in top?.topK ?? const <TopKEntry>[]) e.score],
      totalMs: result.timings.total,
    );
  }

  /// Stops after the picture in flight; what was scored stays.
  void cancel() {
    if (!running) return;
    _generation++;
    _cancel?.complete();
    _cancel = null;
    running = false;
    notice = 'Stopped after $done of ${items.length} pictures.';
    took = startedAt == null ? null : DateTime.now().difference(startedAt!);
    report = scoreBatch(_outcomes());
    _notify();
  }

  void clear() {
    if (running) return;
    for (final item in items) {
      item.outcome = null;
      item.boxes = const [];
    }
    report = null;
    notice = null;
    _notify();
  }

  /// One line per picture, as CSV.
  String toCsv() {
    String q(String v) =>
        v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
    final b = StringBuffer(
      'path,class,predicted,confidence,correct,total_ms,boxes,error\n',
    );
    for (final i in items) {
      final o = i.outcome;
      if (o == null) continue;
      b.writeln(
        [
          q(o.path),
          q(o.truth ?? ''),
          q(o.predicted ?? ''),
          o.confidence?.toStringAsFixed(5) ?? '',
          o.labelled ? '${o.correct}' : '',
          o.totalMs?.toStringAsFixed(2) ?? '',
          o.boxes ?? '',
          q(o.error ?? ''),
        ].join(','),
      );
    }
    return b.toString();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _cancel?.complete();
    super.dispose();
  }
}
