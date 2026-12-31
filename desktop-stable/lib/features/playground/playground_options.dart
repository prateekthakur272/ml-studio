import 'dart:convert';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// The four ways of feeding a model. Camera streams frames; the other three
/// are single runs and use the contract's `image`, `text` and `tensors` modes.
enum PlaygroundMode {
  image('image', 'Vision', 'Run on a picture from a file'),
  camera('camera', 'Camera', 'Run live on a camera'),
  text('text', 'Text', 'Run on text or token ids'),
  tensors('tensors', 'Tensors', 'Feed every input directly');

  const PlaygroundMode(this.wire, this.label, this.subtitle);

  /// The mode name in the contract (camera has no run mode of its own).
  final String wire;
  final String label;
  final String subtitle;

  static PlaygroundMode fromWire(String wire) => switch (wire) {
    'image' => PlaygroundMode.image,
    'text' => PlaygroundMode.text,
    _ => PlaygroundMode.tensors,
  };
}

enum ResizeMode {
  stretch('stretch', 'Stretch'),
  crop('crop', 'Crop centre'),
  letterbox('letterbox', 'Letterbox');

  const ResizeMode(this.wire, this.label);
  final String wire;
  final String label;
}

enum NormPreset {
  none('none', 'None (0 to 255)'),
  unit('unit', 'Unit (0 to 1)'),
  imagenet('imagenet', 'ImageNet mean and std'),
  minus1To1('minus1_1', '-1 to 1'),
  custom('custom', 'Custom');

  const NormPreset(this.wire, this.label);
  final String wire;
  final String label;
}

enum TextPadding {
  longest('longest', 'Longest in batch'),
  maxLength('max_length', 'To max length'),
  none('none', 'None');

  const TextPadding(this.wire, this.label);
  final String wire;
  final String label;
}

enum FillKind {
  zeros('zeros', 'Zeros'),
  ones('ones', 'Ones'),
  randomNormal('random_normal', 'Random normal'),
  randomUniform('random_uniform', 'Random uniform'),
  constant('constant', 'Constant'),
  inline('values', 'Values (JSON)');

  const FillKind(this.wire, this.label);
  final String wire;
  final String label;

  bool get isRandom => this == randomNormal || this == randomUniform;
}

/// Limits from the contract. Anything over them is refused before sending.
abstract final class PlaygroundLimits {
  static const maxImageBytes = 25 * 1024 * 1024;
  static const maxTextBytes = 1024 * 1024;
  static const maxTokenIds = 100000;
  static const maxFedTensorBytes = 256 * 1024 * 1024;
  static const maxInlineValues = 1000000;
  static const maxLabelsBytes = 1024 * 1024;
  static const maxLabels = 100000;
  static const maxDimension = 1000000;
  static const maxImageSide = 16384;
  static const maxFps = 30.0;
  static const defaultFps = 10.0;
  static const maxTopK = 100;
}

/// Labels the user loaded from a `.txt` file, overriding the model's own.
class LabelsChoice {
  const LabelsChoice(this.name, this.labels);
  final String name;
  final List<String> labels;
}

List<double>? _numbers(String text) {
  final parts = text
      .split(RegExp(r'[,\s]+'))
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.isEmpty) return null;
  final out = <double>[];
  for (final part in parts) {
    final v = double.tryParse(part);
    if (v == null || !v.isFinite) return null;
    out.add(v);
  }
  return out;
}

/// What the outputs are, when the worker's own reading is not enough.
enum OutputKind {
  auto('auto', 'Automatic'),
  detection('detection', 'Object detection'),
  classification('classification', 'Classification');

  const OutputKind(this.wire, this.label);
  final String wire;
  final String label;
}

/// The values describing each candidate of a detector with one output.
enum BoxLayout {
  auto('auto', 'Automatic'),
  combined('combined', '4 box values, then class scores'),
  objectness('objectness', '4 box values, objectness, classes'),
  rows6('rows6', '4 corners, score, class');

  const BoxLayout(this.wire, this.label);
  final String wire;
  final String label;
}

enum BoxFormat {
  auto('auto', 'Automatic'),
  xyxy('xyxy', 'x1, y1, x2, y2'),
  cxcywh('cxcywh', 'centre x, y, width, height'),
  yxyx('yxyx', 'y1, x1, y2, x2');

  const BoxFormat(this.wire, this.label);
  final String wire;
  final String label;
}

const defaultConfidence = 0.25;

/// Preprocessing for image and camera modes.
class ImageOptions {
  ResizeMode resize = ResizeMode.stretch;
  bool bgr = false;
  bool grayscale = false;
  NormPreset norm = NormPreset.imagenet;
  String scale = '0.00392157';
  String mean = '0, 0, 0';
  String std = '1, 1, 1';
  String height = '';
  String width = '';
  LabelsChoice? labels;
  OutputKind output = OutputKind.auto;
  BoxLayout boxLayout = BoxLayout.auto;
  BoxFormat boxFormat = BoxFormat.auto;
  String confidence = '$defaultConfidence';

  /// Starts where [model] will be run whatever is chosen, so that the form
  /// says what happens.
  void startFrom(ModelSignature model) {
    final fixed = model.fixedInput;
    resize = fixed ? ResizeMode.letterbox : ResizeMode.stretch;
    norm = fixed || model.normalises ? NormPreset.unit : NormPreset.imagenet;
  }

  /// A sentence naming what is wrong, or null when the options are usable.
  String? validate(ImageSpec spec) {
    final threshold = double.tryParse(confidence.trim());
    if (output != OutputKind.classification &&
        (threshold == null || threshold < 0 || threshold > 1)) {
      return 'Box confidence must be a number from 0 to 1.';
    }
    for (final (name, text, given) in [
      ('Height', height, spec.height),
      ('Width', width, spec.width),
    ]) {
      if (given != null && text.trim().isEmpty) continue;
      final v = int.tryParse(text.trim());
      if (v == null) {
        return given == null && text.trim().isEmpty
            ? '$name is required: this model accepts any size.'
            : '$name must be a whole number.';
      }
      if (v < 1 || v > PlaygroundLimits.maxImageSide) {
        return '$name must be between 1 and ${PlaygroundLimits.maxImageSide}.';
      }
    }
    if (norm == NormPreset.custom) {
      final s = double.tryParse(scale.trim());
      if (s == null || !s.isFinite || s <= 0) {
        return 'Scale must be a number above zero.';
      }
      final channels = spec.channels;
      final m = _numbers(mean);
      final d = _numbers(std);
      if (m == null || (m.length != 1 && m.length != channels)) {
        return 'Mean needs 1 or $channels numbers.';
      }
      if (d == null || (d.length != 1 && d.length != channels)) {
        return 'Std needs 1 or $channels numbers.';
      }
      if (d.any((v) => v == 0)) return 'Std cannot contain zero.';
    }
    return null;
  }

  Map<String, Object?> toJson(
    ImageSpec spec, {
    required int topK,
    Map<String, Object?> otherInputs = const {},
  }) {
    int? size(String text) => int.tryParse(text.trim());
    final threshold = double.tryParse(confidence.trim());
    final detection = <String, Object?>{
      if (boxLayout != BoxLayout.auto) 'layout': boxLayout.wire,
      if (boxFormat != BoxFormat.auto) 'box_format': boxFormat.wire,
      if (threshold != null && threshold != defaultConfidence)
        'confidence': threshold,
    };
    return {
      'input': spec.input,
      'layout': spec.layout,
      'height': ?(size(height) ?? spec.height),
      'width': ?(size(width) ?? spec.width),
      'resize': resize.wire,
      'channel_order': bgr ? 'bgr' : 'rgb',
      'grayscale': spec.channels == 1 || grayscale,
      'normalize': norm == NormPreset.custom
          ? {
              'preset': 'custom',
              'scale': double.parse(scale.trim()),
              'mean': _numbers(mean),
              'std': _numbers(std),
            }
          : {'preset': norm.wire},
      'top_k': topK,
      'labels': ?labels?.labels,
      if (output != OutputKind.auto) 'task': output.wire,
      if (output != OutputKind.classification && detection.isNotEmpty)
        'detection': detection,
      if (otherInputs.isNotEmpty) 'other_inputs': otherInputs,
    };
  }
}

/// Options of text mode.
class TextOptions {
  String text = '';
  String pair = '';
  String maxLength = '128';
  TextPadding padding = TextPadding.longest;
  String tokenIds = '';

  /// Null means the signature's tokenizer.
  String? tokenizerPath;
  LabelsChoice? labels;

  /// The ids typed by the user; null when the field is empty.
  List<int>? get parsedTokenIds {
    final parts = tokenIds
        .split(RegExp(r'[,\s]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;
    final out = <int>[];
    for (final part in parts) {
      final v = int.tryParse(part);
      if (v == null || v < 0) return const [];
      out.add(v);
      if (out.length > PlaygroundLimits.maxTokenIds) return const [];
    }
    return out;
  }

  String? validate(TextSpec spec) {
    final ids = parsedTokenIds;
    if (ids != null && ids.isEmpty) {
      return 'Token ids must be whole numbers, at most '
          '${PlaygroundLimits.maxTokenIds}.';
    }
    if (ids == null) {
      if (text.trim().isEmpty) return 'Enter some text or token ids.';
      if (utf8.encode(text).length + utf8.encode(pair).length >
          PlaygroundLimits.maxTextBytes) {
        return 'The text is over 1 MiB.';
      }
      if ((tokenizerPath ?? spec.tokenizerPath) == null) {
        return 'No tokenizer was found next to the model. Choose a '
            'tokenizer.json or enter token ids.';
      }
    }
    final n = int.tryParse(maxLength.trim());
    if (n == null || n < 1 || n > PlaygroundLimits.maxTokenIds) {
      return 'Max length must be between 1 and ${PlaygroundLimits.maxTokenIds}.';
    }
    return null;
  }

  Map<String, Object?> toJson(
    TextSpec spec, {
    required int topK,
    Map<String, Object?> otherInputs = const {},
  }) {
    final ids = parsedTokenIds;
    return {
      'text': ids == null ? text : '',
      if (ids == null && pair.trim().isNotEmpty) 'text_pair': pair,
      'token_ids': ?ids,
      if (tokenizerPath != null) 'tokenizer_path': tokenizerPath,
      'max_length': int.parse(maxLength.trim()),
      'padding': padding.wire,
      'top_k': topK,
      'labels': ?labels?.labels,
      'other_inputs': otherInputs,
    };
  }
}

int dtypeBytes(String dtype) => switch (dtype) {
  'float64' || 'int64' || 'uint64' || 'complex64' => 8,
  'float32' || 'int32' || 'uint32' => 4,
  'float16' || 'bfloat16' || 'int16' || 'uint16' => 2,
  'int8' || 'uint8' || 'bool' => 1,
  _ => 4,
};

/// What the user chose for one model input in tensors mode.
class TensorInputState {
  TensorInputState(this.spec)
    : dims = [
        for (final d in spec.shape)
          if (d is int) '$d' else '1',
      ];

  final TensorSpec spec;
  FillKind fill = FillKind.zeros;
  String constant = '0';
  String valuesJson = '';
  String seed = '0';

  /// One entry per dimension; only symbolic or unknown ones are editable.
  final List<String> dims;

  bool isEditable(int i) => spec.shape[i] is! int;

  bool get needsShape => spec.shape.any((d) => d is! int);

  String? validate() {
    var elements = 1;
    if (fill != FillKind.inline) {
      for (var i = 0; i < dims.length; i++) {
        final v = int.tryParse(dims[i].trim());
        if (v == null || v < 1 || v > PlaygroundLimits.maxDimension) {
          return '${spec.name}: dimension ${i + 1} must be a whole number '
              'from 1 to ${PlaygroundLimits.maxDimension}.';
        }
        elements *= v;
        if (elements * dtypeBytes(spec.dtype) >
            PlaygroundLimits.maxFedTensorBytes) {
          return '${spec.name}: this shape is over 256 MiB.';
        }
      }
    }
    switch (fill) {
      case FillKind.constant:
        if (_constantValue() == null) {
          return '${spec.name}: the constant must be a number or true/false.';
        }
      case FillKind.inline:
        return _validateValues();
      case _ when fill.isRandom:
        if (int.tryParse(seed.trim()) == null) {
          return '${spec.name}: the seed must be a whole number.';
        }
      default:
    }
    return null;
  }

  Object? _constantValue() {
    final t = constant.trim();
    if (t == 'true') return true;
    if (t == 'false') return false;
    final v = num.tryParse(t);
    return v != null && v.isFinite ? v : null;
  }

  Object? _parsedValues;

  String? _validateValues() {
    if (valuesJson.length > 4 * 1024 * 1024) {
      return '${spec.name}: the values text is too long.';
    }
    final Object? parsed;
    try {
      parsed = jsonDecode(valuesJson);
    } on FormatException {
      return '${spec.name}: the values are not valid JSON, for example '
          '[[1, 2, 3]].';
    }
    if (parsed is! List) {
      return '${spec.name}: values must be a list, for example [[1, 2, 3]].';
    }
    var count = 0;
    final stack = <Object?>[parsed];
    while (stack.isNotEmpty) {
      final item = stack.removeLast();
      if (item is List) {
        stack.addAll(item);
      } else if (item is num || item is bool || item is String) {
        count++;
        if (count > PlaygroundLimits.maxInlineValues) {
          return '${spec.name}: more than 1,000,000 values. Use a fill instead.';
        }
      } else {
        return '${spec.name}: values may contain only numbers.';
      }
    }
    if (count == 0) return '${spec.name}: no values given.';
    _parsedValues = parsed;
    return null;
  }

  Map<String, Object?> toJson() => {
    'fill': fill.wire,
    if (fill != FillKind.inline && needsShape)
      'shape': [for (final d in dims) int.parse(d.trim())],
    if (fill.isRandom) 'seed': int.parse(seed.trim()),
    if (fill == FillKind.constant) 'value': _constantValue(),
    if (fill == FillKind.inline) 'values': _parsedValues,
  };
}

/// Options of tensors mode: one editor per model input.
class TensorOptions {
  TensorOptions(List<TensorSpec> inputs)
    : inputs = [for (final i in inputs) TensorInputState(i)];

  final List<TensorInputState> inputs;

  String? validate() {
    for (final input in inputs) {
      final problem = input.validate();
      if (problem != null) return problem;
    }
    return null;
  }

  Map<String, Object?> toJson({required int topK}) => {
    'inputs': {for (final i in inputs) i.spec.name: i.toJson()},
    'top_k': topK,
  };
}
