@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:test/test.dart';

/// Every model format through the real Python worker: inspect, IR, tensor
/// values and statistics, and refusals.
void main() {
  final config = WorkerConfig.discover(searchFrom: [Directory.current.path])!;
  final fixtures = File('${config.runtimeDirectory}/../fixtures/formats')
      .absolute
      .path;
  String path(String relative) =>
      File('$fixtures/$relative').resolveSymbolicLinksSync();

  late WorkerManager manager;
  setUpAll(() async {
    manager = WorkerManager(config);
    await manager.start();
    expect(manager.state, WorkerState.ready, reason: manager.error?.details);
  });
  tearDownAll(() => manager.dispose());

  Future<ModelIr> graph(String file) async {
    final bytes = await manager.client!.getGraph(file);
    return ModelIr.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    );
  }

  test('advertises all six formats', () {
    expect(
      manager.info!.supportedFormats,
      containsAll([
        'onnx',
        'safetensors',
        'pytorch',
        'tflite',
        'gguf',
        'numpy',
      ]),
    );
  });

  for (final (format, file) in [
    ('safetensors', 'safetensors/weights.safetensors'),
    ('gguf', 'gguf/tiny.gguf'),
    ('numpy', 'numpy/arrays.npz'),
    ('numpy', 'numpy/matrix.npy'),
    ('pytorch', 'pytorch/state_dict.pt'),
    ('pytorch', 'pytorch/checkpoint.pt'),
  ]) {
    test('$file: inspect, tensors, values and statistics', () async {
      final target = path(file);
      final found = await manager.client!.inspectArtifact(target);
      expect(found.format, format);
      expect(found.artifactKind, 'weights_only');

      final ir = await graph(target);
      expect(ir.graphs.first.nodes, isEmpty);
      final tensors = ir.graphs.first.initializers;
      expect(tensors, isNotEmpty);

      final name = tensors.first.name;
      final slice = await manager.client!.readTensorSlice(target, name);
      expect(slice.values, isNotEmpty);
      final stats = await manager.client!.getTensorStats(target, name);
      expect(stats.exact, isTrue);
    });
  }

  test('a TFLite model has an operator graph and can be run', () async {
    final folder = Directory('$fixtures/tflite/image_float');
    final target = folder
        .listSync()
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('.tflite'))
        .resolveSymbolicLinksSync();
    final found = await manager.client!.inspectArtifact(target);
    expect(found.format, 'tflite');
    expect((await graph(target)).graphs.first.nodes, isNotEmpty);
    final signature = await manager.client!.describeModel(target);
    expect(signature.suggestedMode, 'image');
    final result = await manager.client!.runInference(target, 'tensors', {
      'inputs': <String, Object?>{},
    });
    expect(result.outputs, isNotEmpty);
  });

  for (final file in [
    'pytorch/malicious_system.pt',
    'pytorch/malicious_eval.pt',
    'pytorch/malicious_popen.pt',
    'pytorch/full_model.pt',
  ]) {
    test('$file is refused without running anything', () async {
      await expectLater(
        manager.client!.inspectArtifact(path(file)),
        throwsA(
          isA<AppError>().having(
            (e) => e.code,
            'code',
            ErrorCode.unsafeFormatRequiresConsent,
          ),
        ),
      );
      expect(manager.state, WorkerState.ready);
    });
  }

  test('a corrupt file is a coded error, not a crash', () async {
    await expectLater(
      manager.client!.inspectArtifact(
        path('safetensors/bad_overlap.safetensors'),
      ),
      throwsA(isA<AppError>()),
    );
    expect(manager.state, WorkerState.ready);
  });
}
