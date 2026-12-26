import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/playground/chat_controller.dart';
import 'package:ml_studio_desktop/features/playground/chat_view.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

class _Backend implements ChatBackend {
  _Backend({this.template = true});

  final bool template;
  final requests = <Map<String, Object?>>[];

  /// Fed by the test to play the model's side.
  late StreamController<GenerationEvent> answer;

  @override
  Future<ModelSignature> describe(String path) async =>
      ModelSignature.fromJson({
        'model': {'name': 'tiny', 'path': path, 'size_bytes': 1},
        'suggested_mode': 'chat',
        'capabilities': {'chat': true},
        'llm': {
          'architecture': 'llama',
          'context_length': 2048,
          'has_chat_template': template,
        },
      });

  @override
  Stream<GenerationEvent> generate(String path, Map<String, Object?> request) {
    requests.add(request);
    answer = StreamController<GenerationEvent>();
    return answer.stream;
  }
}

void main() {
  Future<ChatController> open(WidgetTester tester, _Backend backend) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ChatController(
      backend: backend,
      modelPath: '/m/tiny.gguf',
      modelName: 'tiny.gguf',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      withServices(FakeServices(), ChatView(controller: controller)),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('a message streams in with its numbers', (tester) async {
    final backend = _Backend();
    final controller = await open(tester, backend);
    expect(find.text('llama'), findsOneWidget);
    expect(controller.mode, ChatMode.chat);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Hello');
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(find.text('Stop'), findsOneWidget);
    expect(backend.requests.single['messages'], [
      {'role': 'user', 'content': 'Hello'},
    ]);

    backend.answer.add(const GenerationEvent(text: 'Hi '));
    backend.answer.add(const GenerationEvent(text: 'there'));
    backend.answer.add(
      const GenerationEvent(
        stats: GenerationStats(
          tokens: 2,
          finishReason: 'stop',
          tokensPerSecond: 40,
        ),
      ),
    );
    await backend.answer.close();
    await tester.pumpAndSettle();
    expect(find.text('Hi there'), findsOneWidget);
    expect(find.textContaining('40.0 tokens/s'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);

    // The second message carries the whole conversation.
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Again');
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect((backend.requests.last['messages']! as List).length, 3);
    await backend.answer.close();
    await tester.pumpAndSettle();
  });

  testWidgets('stopping keeps what arrived; a failure is explained', (
    tester,
  ) async {
    final backend = _Backend();
    final controller = await open(tester, backend);
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Tell me');
    await tester.tap(find.text('Send'));
    await tester.pump();
    backend.answer.add(const GenerationEvent(text: 'Once'));
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.messages.last.text, 'Once');
    expect(controller.generating, isFalse);

    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Again');
    await tester.tap(find.text('Send'));
    await tester.pump();
    backend.answer.addError(
      AppError(
        ErrorCode.artifactCorrupt,
        'The model process stopped.',
        component: 'adapter',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The model process stopped.'), findsOneWidget);
    expect(controller.generating, isFalse);
  });

  testWidgets('a base model starts in continue-text mode; bad settings block', (
    tester,
  ) async {
    final backend = _Backend(template: false);
    final controller = await open(tester, backend);
    expect(controller.mode, ChatMode.completion);
    await tester.enterText(find.byKey(const ValueKey('chat-input')), 'Once');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(backend.requests.single['prompt'], 'Once');
    await backend.answer.close();
    await tester.pumpAndSettle();

    controller.edit(() => controller.temperature = '9');
    await tester.pump();
    expect(find.textContaining('Temperature must be'), findsOneWidget);
    expect(controller.settingsProblem, isNotNull);
  });
}
