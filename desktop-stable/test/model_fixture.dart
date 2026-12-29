import 'dart:convert';
import 'dart:typed_data';

/// A small model IR 1.1 document: x -> Conv(w, b) -> Relu -> Add(x) -> y,
/// with a MaxPool branch from the Conv and an unknown operator.
Map<String, Object?> sampleIr({String version = '1.1', bool docs = true}) {
  Map<String, Object?> tensor(
    String name,
    List<Object?> shape, {
    String provenance = 'declared',
    Map<String, Object?>? stats,
  }) => {
    'name': name,
    'shape': shape,
    'dtype': 'float32',
    'source_dtype': 'FLOAT',
    'provenance': provenance,
    'byte_size': 4,
    'stats': ?stats,
  };

  Map<String, Object?> node(
    int index,
    String op,
    List<String> inputs,
    List<String> outputs, {
    String? sourceId,
    List<Object> attributes = const [],
    String support = 'full',
  }) => {
    'id': 'main/n$index',
    'source_id': sourceId,
    'name': sourceId ?? '$op (unnamed)',
    'domain': 'ai.onnx',
    'operator': op,
    'inputs': inputs,
    'outputs': outputs,
    'attributes': attributes,
    'support_level': support,
  };

  return {
    'schema_version': version,
    'model': {
      'name': 'sample',
      'source_format': 'onnx',
      'framework': 'pytorch',
      'framework_version': '2.1',
      'ir_version': 8,
      'doc_string': 'A model for tests.',
      'metadata_props': {'author': 'tests'},
      'support_level': 'partial',
      'warnings': ['1 operator type(s) are not known'],
      'opsets': {'ai.onnx': 17},
      'operators': docs
          ? {
              'ai.onnx:Conv': {
                'since_version': 11,
                'doc': 'Applies a convolution.\n\nDetails follow here.',
                'inputs': [
                  {'name': 'X', 'option': 'single'},
                  {'name': 'W', 'option': 'single'},
                  {'name': 'B', 'option': 'optional'},
                ],
                'outputs': [
                  {'name': 'Y', 'option': 'single'},
                ],
                'attributes': {
                  'kernel_shape': {
                    'required': false,
                    'description': 'Kernel size.',
                  },
                },
              },
            }
          : <String, Object?>{},
      'graphs': [
        {
          'id': 'main',
          'name': 'g',
          'parent_node': null,
          'inputs': [
            tensor('x', ['batch', 3, 8, 8]),
          ],
          'outputs': [
            tensor('y', ['batch', 4, 8, 8]),
            tensor('z', ['batch', 4, 4, 4], provenance: 'inferred'),
          ],
          'initializers': [
            tensor(
              'w',
              [4, 3, 3, 3],
              stats: {
                'status': 'exact',
                'reason': null,
                'element_count': 108,
                'analyzed_count': 108,
                'min': -0.5,
                'max': 0.75,
                'mean': 0.125,
                'std': 0.3,
                'nonfinite_count': 0,
                'first_values': [0.1, -0.2, 0.3],
              },
            ),
            tensor(
              'b',
              [4],
              stats: {
                'status': 'partial',
                'reason': 'Only the first 2 of 4 elements were analysed.',
                'element_count': 4,
                'analyzed_count': 2,
                'min': 0,
                'max': 1,
                'mean': 0.5,
                'std': 0.5,
                'nonfinite_count': 0,
                'first_values': [0, 1],
              },
            ),
          ],
          'values': [
            tensor('c', ['batch', 4, 8, 8], provenance: 'inferred'),
          ],
          'edges': <Object>[],
          'nodes': [
            node(
              0,
              'Conv',
              ['x', 'w', 'b'],
              ['c'],
              sourceId: 'conv',
              attributes: [
                {
                  'name': 'kernel_shape',
                  'type': 'ints',
                  'value': [3, 3],
                },
                {
                  'name': 'dilations',
                  'type': 'ints',
                  'value': [for (var i = 1; i <= 12; i++) i],
                },
              ],
            ),
            node(1, 'Relu', ['c'], ['r'], sourceId: 'relu'),
            node(2, 'Add', ['r', 'x'], ['y'], sourceId: 'add'),
            node(3, 'MaxPool', ['c'], ['z'], sourceId: 'pool'),
            node(
              4,
              'Mystery',
              <String>[],
              ['m'],
              sourceId: 'odd',
              support: 'unknown',
            ),
          ],
        },
      ],
    },
  };
}

Uint8List sampleBytes({String version = '1.1', bool docs = true}) =>
    Uint8List.fromList(
      utf8.encode(jsonEncode(sampleIr(version: version, docs: docs))),
    );
