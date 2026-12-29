import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:test/test.dart';

void main() {
  test('slice documents of the wrong kind are rejected', () {
    TensorSlice parse(String json) => TensorSlice.parse(
      dtype: 'uint64',
      shape: [1],
      valuesJson: json,
      exact: true,
    );
    expect(() => parse('{}'), throwsFormatException);
    expect(() => parse('nope'), throwsFormatException);
    expect(
      () => parse('[${List.filled(4097, 0).join(',')}]'),
      throwsFormatException,
    );
    expect(parse('[9223372036854775807]').exact, isTrue);
    expect(parse('[18446744073709551615]').exact, isFalse);
  });

  test('statistics never claim exactness the worker did not state', () {
    final stats = TensorStatsResult.parse('{"element_count": 4}');
    expect(stats.exact, isFalse);
    expect(stats.min, isNull);
    expect(stats.sampledElements, 4);
  });
}
