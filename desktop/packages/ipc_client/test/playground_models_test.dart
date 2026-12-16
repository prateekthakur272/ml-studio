import 'dart:convert';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:test/test.dart';

const _signature = '''
{
  "schema_version": "1.0",
  "model": {"name": "resnet", "path": "/abs/model.onnx", "size_bytes": 102400},
  "inputs":  [{"name": "input", "dtype": "float32",
               "shape": ["batch", 3, 224, 224], "role_hint": "image"}],
  "outputs": [{"name": "logits", "dtype": "float32", "shape": ["batch", 1000]}],
  "providers": ["CPUExecutionProvider", "CoreMLExecutionProvider"],
  "suggested_mode": "image",
  "image": {"input": "input", "layout": "NCHW", "channels": 3,
            "height": 224, "width": 224, "dtype": "float32"},
  "text": null,
  "labels": {"path": "/abs/labels.txt", "count": 1000},
  "capabilities": {"image": true, "text": true, "camera": true, "tensors": true},
  "warnings": []
}
''';

const _result = '''
{
  "schema_version": "1.0",
  "provider": "CPUExecutionProvider",
  "timings_ms": {"preprocess": 1.2, "inference": 5.3, "postprocess": 0.4, "total": 7.0},
  "inputs":  [{"name": "input", "dtype": "float32", "shape": [1, 3, 224, 224]}],
  "outputs": [{
    "name": "logits", "dtype": "float32", "shape": [1, 1000],
    "stats": {"min": -3.1, "max": 9.2, "mean": 0.0, "std": 1.4,
              "nan_count": 0, "inf_count": 0, "exact": true},
    "first_values": [0.1, -0.2, "nan", "inf", "-inf"],
    "values_truncated": true
  }],
  "predictions": [{
    "output": "logits", "kind": "classification", "softmax_applied": true,
    "top_k": [{"index": 281, "label": "tabby cat", "score": 0.82}]
  }],
  "tokens": {"ids": [101, 2023], "tokens": ["[CLS]", "this"], "truncated": false},
  "notes": ["scores were softmaxed because the output did not sum to 1"]
}
''';

void main() {
  group('ModelSignature', () {
    test('parses the contract example', () {
      final s = ModelSignature.parse(_signature);
      expect(s.modelName, 'resnet');
      expect(s.sizeBytes, 102400);
      expect(s.inputs.single.shape, ['batch', 3, 224, 224]);
      expect(s.inputs.single.roleHint, 'image');
      expect(s.inputs.single.isStatic, isFalse);
      expect(s.outputs.single.name, 'logits');
      expect(s.providers, hasLength(2));
      expect(s.suggestedMode, 'image');
      expect(s.image!.layout, 'NCHW');
      expect(s.image!.dynamicSize, isFalse);
      expect(s.text, isNull);
      expect(s.labels!.count, 1000);
      expect(s.capabilities.camera, isTrue);
      expect(s.warnings, isEmpty);
    });

    test('keeps unknown dimensions as null and symbolic as strings', () {
      final s = ModelSignature.fromJson({
        'inputs': [
          {
            'name': 'x',
            'dtype': 'int64',
            'shape': ['batch', null, 7],
          },
        ],
        'image': {'input': 'x', 'height': null, 'width': null},
      });
      expect(s.inputs.single.shape, ['batch', null, 7]);
      expect(s.image!.dynamicSize, isTrue);
    });

    test('parses the text block', () {
      final s = ModelSignature.fromJson({
        'text': {
          'input_ids': 'input_ids',
          'attention_mask': 'attention_mask',
          'token_type_ids': null,
          'max_length': 128,
          'tokenizer_path': '/m/tokenizer.json',
          'labels': ['NEG', 'POS'],
        },
      });
      expect(s.text!.attentionMask, 'attention_mask');
      expect(s.text!.tokenTypeIds, isNull);
      expect(s.text!.labels, ['NEG', 'POS']);
      expect(s.text!.maxLength, 128);
    });

    test('an empty object and wrong types never throw', () {
      final empty = ModelSignature.fromJson({});
      expect(empty.inputs, isEmpty);
      expect(empty.suggestedMode, 'tensors');
      expect(empty.capabilities.tensors, isFalse);
      final odd = ModelSignature.fromJson({
        'model': 5,
        'inputs': 'nope',
        'providers': [1, 'CPUExecutionProvider'],
        'capabilities': [],
        'warnings': {'a': 1},
        'image': 3,
        'labels': {'count': 3},
        'future_field': {'x': 1},
      });
      expect(odd.providers, ['CPUExecutionProvider']);
      expect(odd.labels, isNull);
      expect(odd.image, isNull);
    });

    test('a document that is not an object is a FormatException', () {
      expect(() => ModelSignature.parse('[1]'), throwsFormatException);
      expect(() => ModelSignature.parse('{'), throwsFormatException);
    });
  });

  group('InferenceResult', () {
    test('parses the contract example', () {
      final r = InferenceResult.parse(_result);
      expect(r.provider, 'CPUExecutionProvider');
      expect(r.timings.preprocess, 1.2);
      expect(r.timings.total, 7.0);
      expect(r.inputs.single.shape, [1, 3, 224, 224]);
      final out = r.outputs.single;
      expect(out.stats!.exact, isTrue);
      expect(out.stats!.max, 9.2);
      expect(out.valuesTruncated, isTrue);
      expect(r.predictions.single.softmaxApplied, isTrue);
      expect(r.predictions.single.topK.single.label, 'tabby cat');
      expect(r.predictions.single.topK.single.index, 281);
      expect(r.tokens!.tokens, ['[CLS]', 'this']);
      expect(r.tokens!.ids, [101, 2023]);
      expect(r.notes, hasLength(1));
    });

    test('non-finite strings become doubles', () {
      final v = InferenceResult.parse(_result).outputs.single.firstValues;
      expect(v[0], 0.1);
      expect((v[2] as double).isNaN, isTrue);
      expect(v[3], double.infinity);
      expect(v[4], double.negativeInfinity);
    });

    test('non-finite statistics decode', () {
      final r = InferenceResult.fromJson({
        'outputs': [
          {
            'name': 'o',
            'dtype': 'float32',
            'shape': [2],
            'stats': {
              'min': '-inf',
              'max': 'inf',
              'mean': 'nan',
              'exact': false,
            },
          },
        ],
      });
      final s = r.outputs.single.stats!;
      expect(s.min, double.negativeInfinity);
      expect(s.max, double.infinity);
      expect(s.mean!.isNaN, isTrue);
      expect(s.exact, isFalse);
      expect(s.std, isNull);
    });

    test('string tensors keep their text, including "nan"', () {
      final r = InferenceResult.fromJson({
        'outputs': [
          {
            'name': 's',
            'dtype': 'string',
            'shape': [2],
            'stats': null,
            'first_values': ['nan', 'cat'],
          },
        ],
      });
      expect(r.outputs.single.stats, isNull);
      expect(r.outputs.single.firstValues, ['nan', 'cat']);
    });

    test('missing sections and odd types are tolerated', () {
      final r = InferenceResult.fromJson({
        'timings_ms': {'total': '3.5'},
        'predictions': [
          {
            'top_k': [
              {'index': 1.0, 'score': 'nan'},
              'junk',
            ],
          },
        ],
        'tokens': 'x',
        'outputs': [null, 4],
      });
      expect(r.timings.total, isNull);
      expect(r.tokens, isNull);
      expect(r.notes, isEmpty);
      final top = r.predictions.single.topK;
      expect(top.first.index, 1);
      expect(top.first.score.isNaN, isTrue);
      expect(top.first.label, isNull);
      expect(r.outputs, hasLength(2));
    });
  });

  group('CameraFrameResult', () {
    test('parses result json and an error frame', () {
      final frame = CameraFrameResult.fromParts(
        jpeg: [1, 2, 3],
        resultJson: jsonEncode({
          'provider': 'CPUExecutionProvider',
          'timings_ms': {'total': 12.5},
          'predictions': [
            {
              'output': 'o',
              'top_k': [
                {'index': 0, 'label': 'a', 'score': 0.9},
              ],
            },
          ],
        }),
        timestampMs: 1700,
        error: '',
      );
      expect(frame.hasImage, isTrue);
      expect(frame.error, isNull);
      expect(frame.timings.total, 12.5);
      expect(frame.predictions.single.topK.single.label, 'a');
      final failed = CameraFrameResult.fromParts(
        jpeg: const [],
        resultJson: '',
        timestampMs: 0,
        error: 'frame failed',
      );
      expect(failed.error, 'frame failed');
      expect(failed.hasImage, isFalse);
      expect(failed.predictions, isEmpty);
    });

    test('unreadable result json is ignored', () {
      final frame = CameraFrameResult.fromParts(
        jpeg: [1],
        resultJson: 'not json',
        timestampMs: 1,
        error: '',
      );
      expect(frame.predictions, isEmpty);
    });
  });
}
