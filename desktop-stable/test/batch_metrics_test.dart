import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/batch_metrics.dart';

BatchOutcome shot(String truth, List<String> ranked, {double ms = 10}) =>
    BatchOutcome(
      path: '/p/${ranked.join()}',
      truth: truth,
      ranked: ranked,
      scores: [for (var i = 0; i < ranked.length; i++) 0.9 - i * 0.1],
      totalMs: ms,
    );

void main() {
  test('accuracy, per class figures and the matrix agree', () {
    // cats: 3 pictures (2 right, 1 called a dog); dogs: 2 (both right);
    // one bird called a cat.
    final r = scoreBatch([
      shot('cat', ['cat', 'dog']),
      shot('cat', ['cat', 'dog']),
      shot('cat', ['dog', 'cat']),
      shot('dog', ['dog', 'cat']),
      shot('dog', ['dog', 'cat']),
      shot('bird', ['cat', 'bird']),
    ]);
    expect(r.total, 6);
    expect(r.labelled, 6);
    expect(r.correct, 4);
    expect(r.accuracy, closeTo(4 / 6, 1e-12));
    expect(r.top5Accuracy, 1.0, reason: 'every truth is in the top two');
    final byName = {for (final c in r.classes) c.name: c};
    expect(byName['cat']!.support, 3);
    expect(byName['cat']!.truePositive, 2);
    expect(
      byName['cat']!.predicted,
      3,
      reason: 'two cats and the bird were all called cat',
    );
    expect(byName['bird']!.truePositive, 0);
    expect(byName['bird']!.recall, 0);
    expect(byName['bird']!.precision, isNull, reason: 'never said bird');
  });

  test('precision and recall follow their definitions', () {
    final r = scoreBatch([
      shot('cat', ['cat']),
      shot('cat', ['cat']),
      shot('cat', ['dog']),
      shot('dog', ['dog']),
      shot('dog', ['cat']),
    ]);
    final cat = r.classes.firstWhere((c) => c.name == 'cat');
    // Said cat: 3 times (2 right). Cats: 3 (2 found).
    expect(cat.precision, closeTo(2 / 3, 1e-12));
    expect(cat.recall, closeTo(2 / 3, 1e-12));
    expect(cat.f1, closeTo(2 / 3, 1e-12));
    final dog = r.classes.firstWhere((c) => c.name == 'dog');
    expect(dog.precision, closeTo(1 / 2, 1e-12));
    expect(dog.recall, closeTo(1 / 2, 1e-12));
    expect(r.macroF1, closeTo((2 / 3 + 1 / 2) / 2, 1e-12));
  });

  test('the matrix has truth on rows and the prediction on columns', () {
    final r = scoreBatch([
      shot('cat', ['cat']),
      shot('cat', ['dog']),
      shot('cat', ['dog']),
      shot('dog', ['dog']),
    ]);
    expect(r.matrixClasses, ['cat', 'dog']);
    expect(r.matrix, [
      [1, 2],
      [0, 1],
    ]);
    expect(largestMistake(r), 2);
  });

  test('a class the folders do not have is counted apart', () {
    final r = scoreBatch([
      shot('cat', ['fish']),
      shot('cat', ['cat']),
    ]);
    expect(r.matrix, [
      [1],
    ]);
    expect(r.otherPredictions, {'cat': 1});
    expect(r.correct, 1);
  });

  test('names are compared without case or surrounding spaces', () {
    final r = scoreBatch([
      shot('Tabby Cat', ['tabby cat ']),
    ]);
    expect(r.correct, 1);
  });

  test('failed pictures are counted and left out of the scores', () {
    final r = scoreBatch([
      shot('cat', ['cat']),
      const BatchOutcome(path: '/bad.png', truth: 'cat', error: 'not an image'),
    ]);
    expect(r.total, 2);
    expect(r.failed, 1);
    expect(r.labelled, 1);
    expect(r.accuracy, 1.0);
  });

  test('loose pictures give timings and confidence but no accuracy', () {
    final r = scoreBatch([
      const BatchOutcome(
        path: '/a.png',
        ranked: ['cat'],
        scores: [0.8],
        totalMs: 10,
      ),
      const BatchOutcome(
        path: '/b.png',
        ranked: ['dog'],
        scores: [0.6],
        totalMs: 30,
      ),
    ]);
    expect(r.labelled, 0);
    expect(r.accuracy, isNull);
    expect(r.meanConfidence, closeTo(0.7, 1e-12));
    expect(r.p50Ms, 20);
    expect(r.p95Ms, closeTo(29, 1e-9));
  });

  test('a matrix keeps the biggest classes when there are too many', () {
    final outcomes = [
      for (var i = 0; i < 40; i++)
        for (var k = 0; k <= i; k++) shot('c$i', ['c$i']),
    ];
    final r = scoreBatch(outcomes);
    expect(r.classes, hasLength(40));
    expect(r.matrixClasses, hasLength(maxMatrixClasses));
    expect(r.matrixClasses.first, 'c39');
  });

  test('nothing in, nothing to divide by', () {
    final r = scoreBatch(const []);
    expect(r.total, 0);
    expect(r.accuracy, isNull);
    expect(r.p50Ms, isNull);
    expect(r.macroF1, isNull);
  });
}
