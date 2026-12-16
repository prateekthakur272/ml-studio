import 'package:ml_studio_domain/ml_studio_domain.dart';

/// Attributes worth showing first, in this order.
const _priority = [
  'kernel_shape',
  'strides',
  'pads',
  'dilations',
  'group',
  'axis',
  'axes',
  'perm',
  'alpha',
  'beta',
  'epsilon',
  'momentum',
  'to',
  'mode',
  'keepdims',
  'transA',
  'transB',
];

/// A compact value such as `3×3` for a list or `0.5` for a number.
String shortValue(Object? value) {
  if (value is List) {
    final shown = value.take(6).map(shortValue).join('×');
    return value.length > 6 ? '$shown×…' : shown;
  }
  if (value is double) {
    // Four significant digits without trailing zeros: 0.5000 -> 0.5.
    return value
        .toStringAsPrecision(4)
        .replaceAllMapped(RegExp(r'(\.\d*?)0+(?=e|$)'), (m) => m[1]!)
        .replaceFirst(RegExp(r'\.(?=e|$)'), '');
  }
  if (value is Map) return 'tensor';
  return '$value';
}

/// A one-line summary of the attributes that characterise [node], such as
/// `kernel_shape 3×3 · strides 1×1`.
String attributeSummary(IrNode node, {int limit = 3}) {
  final shown = <NodeAttribute>[
    for (final a in node.attributes)
      if (a.graphIds.isEmpty && a.value != null && a.value is! Map) a,
  ];
  int rank(NodeAttribute a) {
    final i = _priority.indexOf(a.name);
    return i < 0 ? _priority.length : i;
  }

  shown.sort((a, b) => rank(a).compareTo(rank(b)));
  return shown
      .take(limit)
      .map((a) => '${a.name} ${shortValue(a.value)}')
      .join(' · ');
}
