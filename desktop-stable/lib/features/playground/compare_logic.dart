import 'dart:math' as math;

import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// How close two runs' outputs are, tensor by tensor. Pure numbers: no I/O.

/// The largest difference allowed before two outputs count as different:
/// |a − b| ≤ [atol] + [rtol] · |b| for every element (numpy's `allclose`).
class Tolerance {
  const Tolerance({this.rtol = 1e-3, this.atol = 1e-5});

  final double rtol;
  final double atol;
}

/// One output of run A against the same output of run B.
class OutputDiff {
  const OutputDiff({
    required this.name,
    required this.shapeA,
    required this.shapeB,
    this.problem,
    this.count = 0,
    this.maxAbs = 0,
    this.meanAbs = 0,
    this.rmse = 0,
    this.maxRel = 0,
    this.maxAt = -1,
    this.cosine,
    this.mismatched = 0,
    this.outside = 0,
    this.top1A,
    this.top1B,
  });

  /// An output that cannot be compared, and why.
  const OutputDiff.unavailable({
    required this.name,
    required this.shapeA,
    required this.shapeB,
    required String this.problem,
  }) : count = 0,
       maxAbs = 0,
       meanAbs = 0,
       rmse = 0,
       maxRel = 0,
       maxAt = -1,
       cosine = null,
       mismatched = 0,
       outside = 0,
       top1A = null,
       top1B = null;

  final String name;
  final List<int> shapeA;
  final List<int> shapeB;

  /// Why it could not be compared (a shape that differs, an omitted tensor).
  final String? problem;

  /// Elements compared with finite values on both sides.
  final int count;
  final double maxAbs;
  final double meanAbs;
  final double rmse;

  /// Largest |a − b| / max(|b|, tiny).
  final double maxRel;

  /// Flat index of the largest absolute difference; −1 when none.
  final int maxAt;

  /// Cosine similarity of the two tensors as vectors; null when either is all zero.
  final double? cosine;

  /// Elements where one side is NaN or infinite and the other is not, or the
  /// infinities differ.
  final int mismatched;

  /// Finite elements that are beyond the tolerance.
  final int outside;

  /// The index of the largest element, for a vector of scores (rank 1, or
  /// rank 2 with one row).
  final int? top1A;
  final int? top1B;

  bool get comparable => problem == null;
  bool get matches => comparable && mismatched == 0 && outside == 0;
  bool? get sameTop1 => top1A == null || top1B == null ? null : top1A == top1B;
}

/// What the whole comparison found.
class Comparison {
  const Comparison(this.outputs, this.tolerance);

  final List<OutputDiff> outputs;
  final Tolerance tolerance;

  bool get comparable =>
      outputs.isNotEmpty && outputs.every((o) => o.comparable);
  bool get matches => comparable && outputs.every((o) => o.matches);
  double get maxAbs => outputs.fold(0.0, (m, o) => math.max(m, o.maxAbs));
}

/// Compares two tensors element by element.
OutputDiff diffOutput(
  RawOutput a,
  RawOutput b,
  Tolerance tolerance, {
  String? name,
}) {
  final label = name ?? a.name;
  final va = a.values, vb = b.values;
  if (va == null || vb == null) {
    return OutputDiff.unavailable(
      name: label,
      shapeA: a.shape,
      shapeB: b.shape,
      problem: va == null
          ? 'Run A did not send this output (${a.omitted ?? 'unknown'}).'
          : 'Run B did not send this output (${b.omitted ?? 'unknown'}).',
    );
  }
  if (!_sameShape(a.shape, b.shape) || va.length != vb.length) {
    return OutputDiff.unavailable(
      name: label,
      shapeA: a.shape,
      shapeB: b.shape,
      problem:
          'The shapes differ: ${_shape(a.shape)} against ${_shape(b.shape)}.',
    );
  }
  var count = 0, mismatched = 0, outside = 0, maxAt = -1;
  var maxAbs = 0.0, sumAbs = 0.0, sumSq = 0.0, maxRel = 0.0;
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < va.length; i++) {
    final x = va[i], y = vb[i];
    final xf = x.isFinite, yf = y.isFinite;
    if (!xf || !yf) {
      final same = (x.isNaN && y.isNaN) || (!xf && !yf && !x.isNaN && x == y);
      if (!same) mismatched++;
      continue;
    }
    final d = (x - y).abs();
    count++;
    sumAbs += d;
    sumSq += d * d;
    if (d > maxAbs) {
      maxAbs = d;
      maxAt = i;
    }
    final rel = d / math.max(y.abs(), 1e-12);
    if (rel > maxRel) maxRel = rel;
    if (d > tolerance.atol + tolerance.rtol * y.abs()) outside++;
    dot += x * y;
    na += x * x;
    nb += y * y;
  }
  return OutputDiff(
    name: label,
    shapeA: a.shape,
    shapeB: b.shape,
    count: count,
    maxAbs: maxAbs,
    meanAbs: count == 0 ? 0 : sumAbs / count,
    rmse: count == 0 ? 0 : math.sqrt(sumSq / count),
    maxRel: maxRel,
    maxAt: maxAt,
    cosine: na == 0 || nb == 0 ? null : dot / (math.sqrt(na) * math.sqrt(nb)),
    mismatched: mismatched,
    outside: outside,
    top1A: _top1(a),
    top1B: _top1(b),
  );
}

/// Pairs the outputs of two runs by name (or by position when the names do
/// not line up but the counts do) and compares each pair.
Comparison compareRuns(
  InferenceResult a,
  InferenceResult b, {
  Tolerance tolerance = const Tolerance(),
}) {
  final ra = a.rawOutputs, rb = b.rawOutputs;
  if (ra.isEmpty || rb.isEmpty) {
    return Comparison(const [], tolerance);
  }
  final byName = {for (final o in rb) o.name: o};
  final namesLineUp = ra.every((o) => byName.containsKey(o.name));
  final diffs = <OutputDiff>[];
  if (namesLineUp && ra.length == rb.length) {
    for (final o in ra) {
      diffs.add(diffOutput(o, byName[o.name]!, tolerance));
    }
  } else if (ra.length == rb.length) {
    for (var i = 0; i < ra.length; i++) {
      diffs.add(
        diffOutput(
          ra[i],
          rb[i],
          tolerance,
          name: ra[i].name == rb[i].name
              ? ra[i].name
              : '${ra[i].name} ↔ ${rb[i].name}',
        ),
      );
    }
  } else {
    diffs.add(
      OutputDiff.unavailable(
        name: 'outputs',
        shapeA: const [],
        shapeB: const [],
        problem:
            'Run A has ${ra.length} outputs and run B has ${rb.length}, so '
            'they cannot be paired.',
      ),
    );
  }
  return Comparison(diffs, tolerance);
}

bool _sameShape(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _shape(List<int> s) => '[${s.join(', ')}]';

int? _top1(RawOutput o) {
  final v = o.values;
  if (v == null || v.length < 2) return null;
  final vector =
      o.shape.length == 1 || (o.shape.length == 2 && o.shape.first == 1);
  if (!vector) return null;
  var best = -1;
  var top = double.negativeInfinity;
  for (var i = 0; i < v.length; i++) {
    if (v[i] > top) {
      top = v[i];
      best = i;
    }
  }
  return best < 0 ? null : best;
}
