@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'system.dart';

/// Needs a real GGUF file: `ML_STUDIO_TEST_GGUF=/path/to/model.gguf`.
void main() {
  final model = Platform.environment['ML_STUDIO_TEST_GGUF'];

  test(
    'a language model answers through the binder, and stops when cancelled',
    () async {
      final worker = WorkerManager(systemRuntime());
      addTearDown(worker.dispose);
      await worker.start();
      await addToSystemProject('llama-cpp-python');
      worker.project = await systemProject();
      final client = worker.client!;

      final signature = await client.describeModel(model!);
      expect(signature.suggestedMode, 'chat');
      expect(signature.llm?.architecture, isNotEmpty);

      final events = await client.generate(model, {
        'mode': 'completion',
        'prompt': 'Once upon a time',
        'max_tokens': 12,
        'temperature': 0,
      }).toList();
      expect(events.last.stats?.tokens, 12);
      expect(events.where((e) => e.text != null), isNotEmpty);

      // Cancelling ends the call and the next one still works.
      final first = client.generate(model, {
        'mode': 'completion',
        'prompt': 'Once upon a time',
        'max_tokens': 4000,
      });
      await first.first;
      final again = await client.generate(model, {
        'mode': 'completion',
        'prompt': 'The',
        'max_tokens': 3,
        'temperature': 0,
      }).toList();
      expect(again.last.stats, isNotNull);
    },
    skip: model == null ? 'no GGUF file named' : null,
  );
}
