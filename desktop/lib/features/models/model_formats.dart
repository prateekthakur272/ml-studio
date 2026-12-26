/// Model formats as the app knows them, filled from the runtime.
library;

import 'package:file_selector/file_selector.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart' show FormatDescription;
import 'package:path/path.dart' as p;

class ModelFormat {
  const ModelFormat(
    this.id,
    this.name,
    this.extensions, {
    this.canRun = false,
    this.weightsOnly = false,
  });

  /// The canonical id used by the worker, the IR and the database.
  final String id;
  final String name;

  /// Lowercase, without the dot.
  final List<String> extensions;

  /// Whether the playground can run it.
  final bool canRun;

  /// Whether the file holds tensors but no model structure.
  final bool weightsOnly;
}

/// The formats the runtime says it can read. The runtime owns these facts; the
/// app learns them when it connects and keeps no table of its own.
List<ModelFormat> get modelFormats => _catalog;
List<ModelFormat> _catalog = const [];

/// Replaces the catalog. An empty list is ignored, so what is already known
/// survives a runtime that is restarting.
void updateFormatCatalog(List<FormatDescription> formats) {
  if (formats.isEmpty) return;
  _catalog = [
    for (final f in formats)
      ModelFormat(
        f.id,
        f.displayName,
        [for (final e in f.extensions) e.startsWith('.') ? e.substring(1) : e],
        canRun: f.canRun,
        weightsOnly: f.artifactKind == 'weights_only',
      ),
  ];
}

ModelFormat? formatById(String id) {
  for (final format in modelFormats) {
    if (format.id == id) return format;
  }
  return null;
}

String _extension(String path) {
  final extension = p.extension(path).toLowerCase();
  return extension.isEmpty ? '' : extension.substring(1);
}

/// The format the extension suggests. The worker decides from the content.
ModelFormat? formatForPath(String path) {
  final extension = _extension(path);
  for (final format in modelFormats) {
    if (format.extensions.contains(extension)) return format;
  }
  return null;
}

/// The words for a format id; unknown ids are shown as they are.
String formatName(String id) => formatById(id)?.name ?? id;

/// The known formats the worker says it can read, in table order.
List<ModelFormat> readableFormats(List<String> supportedFormats) => [
  for (final format in modelFormats)
    if (supportedFormats.contains(format.id)) format,
];

/// Groups for the file picker: everything the worker reads, then each format.
List<XTypeGroup> pickerTypeGroups(List<String> supportedFormats) {
  final formats = readableFormats(supportedFormats);
  if (formats.isEmpty) return const [];
  return [
    if (formats.length > 1)
      XTypeGroup(
        label: 'All supported models',
        extensions: [for (final f in formats) ...f.extensions],
      ),
    for (final format in formats)
      XTypeGroup(label: '${format.name} models', extensions: format.extensions),
  ];
}

const neverRunsCode = 'ML Studio never runs code from model files.';

class Refusal {
  const Refusal(this.code, this.title, this.message);

  final ErrorCode code;
  final String title;
  final String message;
}

const _pickle = Refusal(
  ErrorCode.unsafeFormatRequiresConsent,
  'Executable serialisation is never loaded',
  'Python pickle files can run code when they are opened, so ML Studio never '
      'loads them. Export the weights to SafeTensors, or the model to ONNX, '
      'and import that instead.',
);

Refusal _later(String what, String advice) => Refusal(
  ErrorCode.unsupportedFormat,
  '$what is not supported yet',
  'ML Studio cannot read $what files yet. $advice',
);

/// Why a file is refused by its name alone, without the worker reading it, or
/// null when the worker should decide.
Refusal? refusalFor(String path) {
  if (p.basename(path).toLowerCase() == 'saved_model.pb') {
    return _later(
      'TensorFlow SavedModel',
      'Convert the model to TensorFlow Lite or ONNX.',
    );
  }
  return switch (_extension(path)) {
    'pkl' || 'pickle' || 'joblib' => _pickle,
    'pb' => _later(
      'TensorFlow SavedModel or frozen graph',
      'Convert the model to TensorFlow Lite or ONNX.',
    ),
    'h5' || 'hdf5' || 'keras' => _later(
      'Keras (HDF5 and .keras)',
      'Convert the model to TensorFlow Lite or ONNX.',
    ),
    'mlmodel' || 'mlpackage' => _later('Core ML', 'Export the model to ONNX.'),
    'engine' ||
    'trt' => _later('TensorRT engine', 'Import the model it was built from.'),
    'msgpack' ||
    'flax' => _later('JAX / Flax', 'Export the weights to SafeTensors.'),
    _ => null,
  };
}

/// Why this format cannot be run in the playground, or null when it can.
/// [supportedOperations] is null while no worker is running: the playground
/// tab itself explains that.
String? playgroundBlockedReason(
  String format,
  List<String>? supportedOperations,
) {
  if (formatById(format)?.canRun != true) {
    return '${formatName(format)} files cannot be run here yet; open the '
        'Tensors view to inspect the weights';
  }
  final needed = format == 'gguf' ? 'inference.llm' : 'inference.run';
  if (supportedOperations != null && !supportedOperations.contains(needed)) {
    return 'The running worker cannot run models. Check the runtime in '
        'Settings.';
  }
  return null;
}

/// `graph and weights`, `graph only` or `weights only`.
String kindLabel(String artifactKind) => switch (artifactKind) {
  'complete' => 'graph and weights',
  'weights_only' => 'weights only',
  _ => 'graph only',
};
