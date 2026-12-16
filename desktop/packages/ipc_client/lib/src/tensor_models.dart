import 'dart:convert';

import 'playground_models.dart' show decodeJsonObject;

/// Typed views of the `ReadTensorSlice` and `GetTensorStats` answers
/// (docs/architecture/formats.md). Parsing is defensive; only documents of the
/// wrong overall kind are rejected, with [FormatException].

/// The most elements one slice request may ask for.
const maxSliceElements = 4096;

double? _number(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) {
    return switch (v.toLowerCase()) {
      'nan' => double.nan,
      'inf' || '+inf' || 'infinity' => double.infinity,
      '-inf' || '-infinity' => double.negativeInfinity,
      _ => null,
    };
  }
  return null;
}

int _count(Object? v) => v is num && v.isFinite ? v.toInt() : 0;

/// A bounded window of a tensor's values, flat in row-major order.
class TensorSlice {
  const TensorSlice({
    required this.dtype,
    required this.shape,
    required this.values,
    required this.exact,
    this.note = '',
  });

  /// [valuesJson] is a flat JSON array; non-finite floats arrive as the
  /// strings `nan`, `inf` and `-inf` and become doubles here.
  factory TensorSlice.parse({
    required String dtype,
    required List<int> shape,
    required String valuesJson,
    required bool exact,
    String note = '',
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(valuesJson);
    } on FormatException {
      throw const FormatException('values are not valid JSON');
    }
    if (decoded is! List) {
      throw const FormatException('values are not a JSON array');
    }
    if (decoded.length > maxSliceElements) {
      throw const FormatException('more values than the slice limit');
    }
    final numeric = dtype != 'string' && dtype != 'str';
    // An integer beyond int64 (possible for uint64) is decoded as a double.
    var precise = true;
    final integral = dtype.startsWith('int') || dtype.startsWith('uint');
    final values = <Object?>[];
    for (final value in decoded) {
      if (numeric && value is String) {
        values.add(_number(value) ?? value);
      } else {
        if (integral && value is double) precise = false;
        values.add(value);
      }
    }
    return TensorSlice(
      dtype: dtype,
      shape: List.unmodifiable(shape),
      values: List.unmodifiable(values),
      exact: exact && precise,
      note: note,
    );
  }

  final String dtype;
  final List<int> shape;
  final List<Object?> values;

  /// False when some value could not be represented exactly.
  final bool exact;
  final String note;
}

/// Statistics of one stored tensor, computed by the worker.
class TensorStatsResult {
  const TensorStatsResult({
    required this.min,
    required this.max,
    required this.mean,
    required this.std,
    required this.nanCount,
    required this.infCount,
    required this.zeroCount,
    required this.elementCount,
    required this.sampledElements,
    required this.exact,
  });

  factory TensorStatsResult.parse(String statsJson) {
    final m = decodeJsonObject(statsJson);
    final elements = _count(m['element_count']);
    return TensorStatsResult(
      min: _number(m['min']),
      max: _number(m['max']),
      mean: _number(m['mean']),
      std: _number(m['std']),
      nanCount: _count(m['nan_count']),
      infCount: _count(m['inf_count']),
      zeroCount: _count(m['zero_count']),
      elementCount: elements,
      sampledElements: m['sampled_elements'] is num
          ? _count(m['sampled_elements'])
          : elements,
      // Never claim exactness the worker did not state.
      exact: m['exact'] == true,
    );
  }

  final double? min;
  final double? max;
  final double? mean;
  final double? std;
  final int nanCount;
  final int infCount;
  final int zeroCount;
  final int elementCount;
  final int sampledElements;

  /// False when computed over a sample.
  final bool exact;
}
