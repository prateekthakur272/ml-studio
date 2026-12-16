import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:test/test.dart';

Map<String, Object?> weightsIr({
  String version = '1.1',
  Object? details,
  Map<String, Object?> extra = const {},
}) => {
  'schema_version': version,
  'model': {
    'name': 'w',
    'source_format': 'gguf',
    'support_level': 'partial',
    'warnings': ['part of the file was not read'],
    'format_details': ?details,
    'some_future_field': {'a': 1},
    'graphs': [
      {
        'id': 'main',
        'name': '',
        'nodes': <Object>[],
        'edges': <Object>[],
        'inputs': <Object>[],
        'outputs': <Object>[],
        'initializers': [
          {
            'name': 'blk.0.attn.weight',
            'shape': [4, 8],
            'dtype': 'q4_k',
            'source_dtype': 'Q4_K',
            'provenance': 'declared',
            'byte_size': 20,
            'external': false,
            'another_future_field': true,
            ...extra,
          },
        ],
      },
    ],
  },
};

void main() {
  test('weights-only documents parse with format details and group', () {
    final ir = ModelIr.fromJson(
      weightsIr(
        details: {
          'version': 3,
          'metadata': {'general.name': 'x'},
        },
        extra: {'group': 'blk.0.attn'},
      ),
    );
    expect(ir.formatDetails['version'], 3);
    expect((ir.formatDetails['metadata'] as Map)['general.name'], 'x');
    expect(ir.opsets, isEmpty);
    final tensor = ir.graphs.single.initializers.single;
    expect(tensor.group, 'blk.0.attn');
    expect(tensor.quantization, isNull);
    expect(tensor.elementCount, 32);
    expect(ir.graphs.single.nodes, isEmpty);
  });

  test('both IR versions are accepted and others are not', () {
    expect(ModelIr.fromJson(weightsIr(version: '1.0')).name, 'w');
    expect(ModelIr.fromJson(weightsIr(version: '1.1')).name, 'w');
    expect(
      () => ModelIr.fromJson(weightsIr(version: '2.0')),
      throwsFormatException,
    );
  });

  test('quantization reads scalar and per-axis parameters', () {
    TensorQuantization? read(Object? q) =>
        ModelIr.fromJson(weightsIr(extra: {'quantization': q}))
            .graphs
            .single
            .initializers
            .single
            .quantization;

    final scalar = read({
      'scheme': 'affine',
      'scale': 0.5,
      'zero_point': -128,
      'axis': null,
    })!;
    expect(scalar.summary, 'affine, scale 0.5, zero point -128');
    final perAxis = read({
      'scale': [0.1, 0.2],
      'zero_point': [0, 0],
      'axis': 1,
    })!;
    expect(perAxis.summary, 'quantized, 2 scales, 2 zero points, axis 1');
  });

  test('oddly typed additive fields never crash', () {
    for (final bad in [
      'text',
      3,
      <Object>[],
      <String, Object?>{},
      {'scale': 'x', 'zero_point': null, 'scheme': 4},
    ]) {
      final ir = ModelIr.fromJson(
        weightsIr(details: bad, extra: {'quantization': bad, 'group': 7}),
      );
      final tensor = ir.graphs.single.initializers.single;
      expect(tensor.quantization, isNull);
      expect(tensor.group, isNull);
    }
    expect(ModelIr.fromJson(weightsIr(details: 'no')).formatDetails, isEmpty);
  });
}
