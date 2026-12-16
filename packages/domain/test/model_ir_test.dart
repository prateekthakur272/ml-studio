import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:test/test.dart';

Map<String, Object?> tensor(
  String name,
  List<Object?> shape, {
  Object? stats,
}) => {
  'name': name,
  'shape': shape,
  'dtype': 'float32',
  'source_dtype': 'FLOAT',
  'provenance': 'declared',
  'byte_size': 4 * shape.whereType<int>().fold<int>(1, (a, b) => a * b),
  'stats': ?stats,
};

Map<String, Object?> node(
  String id,
  String op,
  List<String> inputs,
  List<String> outputs,
) => {
  'id': id,
  'source_id': null,
  'name': id,
  'domain': 'ai.onnx',
  'operator': op,
  'inputs': inputs,
  'outputs': outputs,
  'attributes': <Object>[],
  'support_level': 'full',
};

Map<String, Object?> ir({String version = '1.1'}) => {
  'schema_version': version,
  'model': {
    'name': 'm',
    'source_format': 'onnx',
    'ir_version': 8,
    'model_version': 3,
    'doc_string': 'About',
    'metadata_props': {'author': 'me'},
    'support_level': 'full',
    'warnings': <String>[],
    'opsets': {'ai.onnx': 17},
    'operators': {
      'ai.onnx:Conv': {
        'since_version': 11,
        'doc': 'First paragraph.\n\nSecond paragraph.',
        'inputs': [
          {'name': 'X', 'option': 'single'},
          {'name': 'W', 'option': 'single'},
          {'name': 'B', 'option': 'optional'},
        ],
        'outputs': [
          {'name': 'Y', 'option': 'single'},
        ],
        'attributes': {
          'group': {'required': false, 'description': 'Groups.'},
          'kernel_shape': {'required': true, 'description': 'Kernel.'},
        },
      },
      'ai.onnx:Concat': {
        'since_version': 13,
        'doc': 'Joins.',
        'inputs': [
          {'name': 'inputs', 'option': 'variadic'},
        ],
        'outputs': <Object>[],
      },
    },
    'graphs': [
      {
        'id': 'main',
        'name': 'g',
        'parent_node': null,
        'doc_string': 'Graph doc',
        'inputs': [
          tensor('x', ['batch', 3]),
        ],
        'outputs': [
          tensor('y', [1]),
        ],
        'initializers': [
          tensor(
            'w',
            [2, 3],
            stats: {
              'status': 'partial',
              'reason': 'Only a prefix.',
              'element_count': 6,
              'analyzed_count': 4,
              'min': -1,
              'max': 2.5,
              'mean': 0.5,
              'std': 1.0,
              'nonfinite_count': 1,
              'first_values': [1.0, 'nan'],
            },
          ),
          tensor('b', [4]),
        ],
        'values': <Object>[],
        'edges': <Object>[],
        'nodes': [
          node('main/n0', 'Conv', ['x', 'w', 'b'], ['c']),
          node('main/n1', 'Relu', ['c'], ['r']),
          node('main/n2', 'Add', ['r', 'c'], ['y']),
        ],
      },
    ],
  },
};

void main() {
  test('reads IR 1.1 additions', () {
    final model = ModelIr.fromJson(ir());
    expect(model.irVersion, 8);
    expect(model.modelVersion, 3);
    expect(model.docString, 'About');
    expect(model.metadataProps, {'author': 'me'});
    final conv = model.graphs.single.nodes.first;
    expect(conv.schema?.sinceVersion, 11);
    expect(conv.schema?.summary, 'First paragraph.');
    expect(conv.schema?.inputName(1), 'W');
    expect(conv.schema?.inputName(3), isNull);
    expect(conv.schema?.requiredAttributes, {'kernel_shape'});
    expect(conv.schema?.attributeDocs['group'], 'Groups.');
    expect(model.graphs.single.nodes[1].schema, isNull);
    expect(model.graphs.single.docString, 'Graph doc');
  });

  test('variadic parameters repeat their name', () {
    final concat = ModelIr.fromJson(ir()).operators['ai.onnx:Concat']!;
    expect(concat.inputName(0), 'inputs');
    expect(concat.inputName(7), 'inputs');
    expect(concat.outputName(0), isNull);
  });

  test('statistics keep their exact or partial label', () {
    final weight = ModelIr.fromJson(ir()).graphs.single.initializers.first;
    final stats = weight.stats!;
    expect(stats.isExact, isFalse);
    expect(stats.status, 'partial');
    expect(stats.analyzedCount, 4);
    expect(stats.min, -1);
    expect(stats.nonFiniteCount, 1);
    expect(stats.firstValues, [1.0, 'nan']);
    expect(weight.elementCount, 6);
    expect(
      ModelIr.fromJson(ir()).graphs.single.inputs.first.elementCount,
      isNull,
    );
  });

  test('IR 1.0 documents still load without the new fields', () {
    final json = ir(version: '1.0');
    final model = json['model']! as Map<String, Object?>
      ..remove('operators')
      ..remove('metadata_props')
      ..remove('doc_string');
    expect(model, isNotEmpty);
    final read = ModelIr.fromJson(json);
    expect(read.operators, isEmpty);
    expect(read.metadataProps, isEmpty);
    expect(read.graphs.single.nodes.first.schema, isNull);
  });

  test('rejects unknown IR versions', () {
    expect(() => ModelIr.fromJson(ir(version: '2.0')), throwsFormatException);
  });

  test('indexes producers, consumers, counts and parameters', () {
    final graph = ModelIr.fromJson(ir()).graphs.single;
    expect(graph.producers['c']!.id, 'main/n0');
    expect(graph.consumers['c']!.map((n) => n.id), ['main/n1', 'main/n2']);
    expect(graph.producers['x'], isNull);
    expect(graph.operatorCounts.map((e) => e.key), ['Add', 'Conv', 'Relu']);
    expect(graph.parameterTotals, (10, 40));
  });

  test('classifies operators into families', () {
    expect(OperatorCategory.of('Conv'), OperatorCategory.convolution);
    expect(OperatorCategory.of('Relu'), OperatorCategory.activation);
    expect(OperatorCategory.of('MaxPool'), OperatorCategory.pooling);
    expect(
      OperatorCategory.of('LayerNormalization'),
      OperatorCategory.normalization,
    );
    expect(OperatorCategory.of('Reshape'), OperatorCategory.tensor);
    expect(OperatorCategory.of('MatMul'), OperatorCategory.math);
    expect(OperatorCategory.of('Mystery'), OperatorCategory.other);
  });
}
