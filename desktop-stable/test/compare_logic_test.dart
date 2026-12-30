import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/playground/compare_logic.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

RawOutput out(String name, List<double> values, {List<int>? shape}) =>
    RawOutput(
      name: name,
      dtype: 'float32',
      shape: shape ?? [values.length],
      values: Float32List.fromList(values),
    );

InferenceResult result(List<RawOutput> raw) => InferenceResult(
  provider: 'CPU',
  timings: const Timings(),
  inputs: const [],
  outputs: const [],
  predictions: const [],
  tokens: null,
  notes: const [],
  rawOutputs: raw,
);

void main() {
  const tol = Tolerance(rtol: 1e-3, atol: 1e-5);

  test('identical tensors match exactly', () {
    final d = diffOutput(out('y', [1, 2, 3]), out('y', [1, 2, 3]), tol);
    expect(d.matches, isTrue);
    expect(d.maxAbs, 0);
    expect(d.cosine, closeTo(1, 1e-12));
    expect(d.maxAt, -1);
  });

  test('the error figures are computed over the finite elements', () {
    final d = diffOutput(out('y', [1, 2, 3, 4]), out('y', [1, 2.5, 3, 3]), tol);
    expect(d.count, 4);
    expect(d.maxAbs, closeTo(1.0, 1e-6));
    expect(d.maxAt, 3);
    expect(d.meanAbs, closeTo(0.375, 1e-6));
    expect(d.rmse, closeTo(0.559017, 1e-5));
    expect(d.maxRel, closeTo(1 / 3, 1e-5));
    expect(d.outside, 2);
    expect(d.matches, isFalse);
  });

  test('tolerance is relative to the second tensor plus an absolute floor', () {
    final close = diffOutput(
      out('y', [1000.5]),
      out('y', [1000.0]),
      const Tolerance(rtol: 1e-3, atol: 0),
    );
    expect(close.matches, isTrue, reason: '0.5 ≤ 1e-3 · 1000');
    final far = diffOutput(
      out('y', [1.0]),
      out('y', [1.01]),
      const Tolerance(rtol: 1e-3, atol: 1e-5),
    );
    expect(far.matches, isFalse);
  });

  test('NaN against NaN agrees; NaN against a number does not', () {
    final nan = double.nan;
    final same = diffOutput(out('y', [nan, 1]), out('y', [nan, 1]), tol);
    expect(same.matches, isTrue);
    expect(same.count, 1);
    final differ = diffOutput(out('y', [nan, 1]), out('y', [2, 1]), tol);
    expect(differ.mismatched, 1);
    expect(differ.matches, isFalse);
    final inf = double.infinity;
    expect(diffOutput(out('y', [inf]), out('y', [inf]), tol).matches, isTrue);
    expect(diffOutput(out('y', [inf]), out('y', [-inf]), tol).mismatched, 1);
  });

  test('cosine similarity is undefined for an all-zero tensor', () {
    expect(diffOutput(out('y', [0, 0]), out('y', [1, 2]), tol).cosine, isNull);
    final orthogonal = diffOutput(out('y', [1, 0]), out('y', [0, 1]), tol);
    expect(orthogonal.cosine, closeTo(0, 1e-12));
  });

  test('top-1 is read from score vectors and compared', () {
    final agree = diffOutput(
      out('s', [0.1, 0.7, 0.2], shape: [1, 3]),
      out('s', [0.2, 0.6, 0.2], shape: [1, 3]),
      tol,
    );
    expect(agree.top1A, 1);
    expect(agree.sameTop1, isTrue);
    final differ = diffOutput(
      out('s', [0.5, 0.4, 0.1]),
      out('s', [0.4, 0.5, 0.1]),
      tol,
    );
    expect(differ.sameTop1, isFalse);
    // A feature map is not a score vector.
    final map = diffOutput(
      out('f', [1, 2, 3, 4], shape: [1, 2, 2]),
      out('f', [1, 2, 3, 4], shape: [1, 2, 2]),
      tol,
    );
    expect(map.sameTop1, isNull);
  });

  test('different shapes and omitted tensors say so', () {
    final shapes = diffOutput(
      out('y', [1, 2, 3, 4], shape: [2, 2]),
      out('y', [1, 2, 3, 4], shape: [4]),
      tol,
    );
    expect(shapes.comparable, isFalse);
    expect(shapes.problem, contains('[2, 2] against [4]'));
    const omitted = RawOutput(
      name: 'y',
      dtype: 'float32',
      shape: [3],
      omitted: 'larger than 1,048,576 elements',
    );
    final big = diffOutput(omitted, out('y', [1, 2, 3]), tol);
    expect(big.problem, contains('Run A did not send'));
    expect(big.problem, contains('larger than'));
  });

  test('outputs are paired by name, then by position', () {
    final byName = compareRuns(
      result([
        out('a', [1]),
        out('b', [2]),
      ]),
      result([
        out('b', [2]),
        out('a', [1]),
      ]),
    );
    expect(byName.matches, isTrue);
    expect(byName.outputs.map((o) => o.name), ['a', 'b']);
    final byPosition = compareRuns(
      result([
        out('logits_a', [1]),
      ]),
      result([
        out('logits_b', [1]),
      ]),
    );
    expect(byPosition.matches, isTrue);
    expect(byPosition.outputs.single.name, 'logits_a ↔ logits_b');
    final uneven = compareRuns(
      result([
        out('a', [1]),
      ]),
      result([
        out('a', [1]),
        out('b', [2]),
      ]),
    );
    expect(uneven.comparable, isFalse);
  });

  test('a run without whole outputs cannot be compared', () {
    final c = compareRuns(
      result(const []),
      result([
        out('a', [1]),
      ]),
    );
    expect(c.comparable, isFalse);
    expect(c.matches, isFalse);
  });
}
