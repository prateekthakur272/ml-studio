import 'dart:math' as math;

/// What a model said about one picture, and what the folder says it is.
class BatchOutcome {
  const BatchOutcome({
    required this.path,
    this.truth,
    this.ranked = const [],
    this.scores = const [],
    this.totalMs,
    this.boxes,
    this.error,
  });

  final String path;

  /// The class the picture's folder names; null for a loose picture.
  final String? truth;

  /// Class names, best first (the top few the model returned).
  final List<String> ranked;
  final List<double> scores;
  final double? totalMs;

  /// Boxes found, for a detector (which has no class to score).
  final int? boxes;
  final String? error;

  bool get failed => error != null;
  String? get predicted => ranked.firstOrNull;
  double? get confidence => scores.firstOrNull;
  bool get labelled => truth != null && !failed && ranked.isNotEmpty;
  bool get correct => labelled && _same(predicted!, truth!);
  bool topK(int k) =>
      labelled && ranked.take(k).any((name) => _same(name, truth!));
}

bool _same(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

class ClassScore {
  const ClassScore({
    required this.name,
    required this.support,
    required this.truePositive,
    required this.predicted,
  });

  final String name;

  /// Pictures of this class.
  final int support;
  final int truePositive;

  /// Pictures the model said were this class.
  final int predicted;

  double? get precision => predicted == 0 ? null : truePositive / predicted;
  double? get recall => support == 0 ? null : truePositive / support;
  double? get f1 {
    final p = precision, r = recall;
    if (p == null || r == null || p + r == 0) return null;
    return 2 * p * r / (p + r);
  }
}

/// The scores of a batch: accuracy, per class figures, and who was mistaken
/// for whom.
class BatchReport {
  const BatchReport({
    required this.total,
    required this.failed,
    required this.labelled,
    required this.correct,
    required this.top5,
    required this.classes,
    required this.matrix,
    required this.matrixClasses,
    required this.meanConfidence,
    required this.p50Ms,
    required this.p95Ms,
    required this.otherPredictions,
  });

  /// Pictures given to the model.
  final int total;
  final int failed;

  /// Pictures with a known class that the model answered for.
  final int labelled;
  final int correct;
  final int top5;
  final List<ClassScore> classes;

  /// `matrix[truth][predicted]` over [matrixClasses]; a prediction outside
  /// them is counted in [otherPredictions] for the truth's row.
  final List<List<int>> matrix;
  final List<String> matrixClasses;
  final Map<String, int> otherPredictions;
  final double? meanConfidence;
  final double? p50Ms;
  final double? p95Ms;

  double? get accuracy => labelled == 0 ? null : correct / labelled;
  double? get top5Accuracy => labelled == 0 ? null : top5 / labelled;

  double? get macroF1 {
    final scores = [for (final c in classes) ?c.f1];
    return scores.isEmpty
        ? null
        : scores.reduce((a, b) => a + b) / scores.length;
  }
}

/// The classes shown in the confusion matrix, at most.
const maxMatrixClasses = 30;

double? _percentile(List<double> sorted, double fraction) {
  if (sorted.isEmpty) return null;
  final position = (sorted.length - 1) * fraction;
  final low = position.floor(), high = position.ceil();
  if (low == high) return sorted[low];
  return sorted[low] + (sorted[high] - sorted[low]) * (position - low);
}

BatchReport scoreBatch(List<BatchOutcome> outcomes) {
  final answered = outcomes.where((o) => !o.failed).toList();
  final labelled = outcomes.where((o) => o.labelled).toList();

  // Classes in the order of how many pictures they have, so the matrix keeps
  // the ones that matter when there are too many.
  final support = <String, int>{};
  final display = <String, String>{};
  for (final o in labelled) {
    final key = o.truth!.trim().toLowerCase();
    support[key] = (support[key] ?? 0) + 1;
    display.putIfAbsent(key, () => o.truth!.trim());
  }
  final order = support.keys.toList()
    ..sort((a, b) {
      final byCount = support[b]!.compareTo(support[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  final shown = order.take(maxMatrixClasses).toList();
  final index = {for (final (i, k) in shown.indexed) k: i};

  final matrix = [for (final _ in shown) List.filled(shown.length, 0)];
  final other = <String, int>{};
  final predictedCount = <String, int>{};
  final truePositive = <String, int>{};
  for (final o in labelled) {
    final t = o.truth!.trim().toLowerCase();
    final p = o.predicted!.trim().toLowerCase();
    predictedCount[p] = (predictedCount[p] ?? 0) + 1;
    if (t == p) truePositive[t] = (truePositive[t] ?? 0) + 1;
    final row = index[t];
    if (row == null) continue;
    final col = index[p];
    if (col == null) {
      other[display[t]!] = (other[display[t]!] ?? 0) + 1;
    } else {
      matrix[row][col]++;
    }
  }

  final times = [for (final o in answered) ?o.totalMs]..sort();
  final confidences = [for (final o in answered) ?o.confidence];
  return BatchReport(
    total: outcomes.length,
    failed: outcomes.length - answered.length,
    labelled: labelled.length,
    correct: labelled.where((o) => o.correct).length,
    top5: labelled.where((o) => o.topK(5)).length,
    classes: [
      for (final k in order)
        ClassScore(
          name: display[k]!,
          support: support[k]!,
          truePositive: truePositive[k] ?? 0,
          predicted: predictedCount[k] ?? 0,
        ),
    ],
    matrix: matrix,
    matrixClasses: [for (final k in shown) display[k]!],
    otherPredictions: other,
    meanConfidence: confidences.isEmpty
        ? null
        : confidences.reduce((a, b) => a + b) / confidences.length,
    p50Ms: _percentile(times, 0.5),
    p95Ms: _percentile(times, 0.95),
  );
}

/// How many times the biggest cell of the matrix's off-diagonal part is — for
/// shading.
int largestMistake(BatchReport r) {
  var best = 0;
  for (var i = 0; i < r.matrix.length; i++) {
    for (var j = 0; j < r.matrix[i].length; j++) {
      if (i != j) best = math.max(best, r.matrix[i][j]);
    }
  }
  return best;
}
