import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../core/log.dart';

/// What chat needs from the worker, so tests can fake it.
abstract class ChatBackend {
  Future<ModelSignature> describe(String path);
  Stream<GenerationEvent> generate(String path, Map<String, Object?> request);
}

class RuntimeChatBackend implements ChatBackend {
  RuntimeChatBackend(this.worker);

  final WorkerManager worker;

  RuntimeClient get _client =>
      worker.client ??
      (throw AppError(
        ErrorCode.workerDisconnected,
        'Models run in the Python worker, and it is stopped. Start it in '
        'Settings, then try again.',
        component: 'chat',
        recoverable: true,
      ));

  @override
  Future<ModelSignature> describe(String path) => _client.describeModel(path);

  @override
  Stream<GenerationEvent> generate(String path, Map<String, Object?> request) =>
      _client.generate(path, request);
}

enum ChatRole { user, assistant }

class ChatMessage {
  ChatMessage(this.role, this.text, {this.stats, this.error});

  final ChatRole role;
  String text;
  GenerationStats? stats;

  /// Why the answer stopped early, in plain words.
  String? error;
}

/// How a model is asked: a conversation, or text to continue.
enum ChatMode { chat, completion }

/// State of one open chat tab.
class ChatController extends ChangeNotifier {
  ChatController({
    required this.backend,
    required this.modelPath,
    required this.modelName,
    this.log,
  });

  final ChatBackend backend;
  final String modelPath;
  final String modelName;
  final LogStore? log;

  bool _disposed = false;

  bool loading = false;
  ModelSignature? signature;
  AppError? loadError;

  ChatMode mode = ChatMode.chat;
  final messages = <ChatMessage>[];
  bool generating = false;
  AppError? error;
  StreamSubscription<GenerationEvent>? _subscription;
  Completer<void>? _finished;

  // Settings, kept as text so a half-typed number is not lost.
  String system = '';
  String temperature = '0.7';
  String maxTokens = '512';
  String topP = '0.95';
  String topK = '40';
  String seed = '';
  String context = '';

  LlmHeader? get llm => signature?.llm;

  Future<void> load() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      final found = await backend.describe(modelPath);
      if (_disposed) return;
      signature = found;
      // A model that does not say how to format a conversation is a base
      // model; asking it to chat gives poor answers.
      mode = found.llm?.hasChatTemplate == false
          ? ChatMode.completion
          : ChatMode.chat;
    } on AppError catch (failure) {
      loadError = failure;
    }
    loading = false;
    _notify();
  }

  void edit(VoidCallback change) {
    change();
    _notify();
  }

  /// A sentence naming what is wrong with the settings, or null.
  String? get settingsProblem {
    String? number(
      String name,
      String text,
      num low,
      num high, {
      bool whole = false,
    }) {
      final v = num.tryParse(text.trim());
      if (v == null ||
          v < low ||
          v > high ||
          (whole && v != v.roundToDouble())) {
        return '$name must be ${whole ? 'a whole number' : 'a number'} from '
            '$low to $high.';
      }
      return null;
    }

    return number('Temperature', temperature, 0, 2) ??
        number('Maximum length', maxTokens, 1, 8192, whole: true) ??
        number('Top p', topP, 0, 1) ??
        number('Top k', topK, 0, 1000, whole: true) ??
        (seed.trim().isEmpty
            ? null
            : number('Seed', seed, 0, 2147483647, whole: true)) ??
        (context.trim().isEmpty
            ? null
            : number('Context size', context, 256, 32768, whole: true));
  }

  Map<String, Object?> _request(String prompt) {
    int? whole(String text) => int.tryParse(text.trim());
    return {
      'mode': mode.name,
      if (mode == ChatMode.chat)
        'messages': [
          if (system.trim().isNotEmpty) {'role': 'system', 'content': system},
          for (final m in messages)
            if (m.error == null && m.text.isNotEmpty)
              {'role': m.role.name, 'content': m.text},
        ]
      else
        'prompt': prompt,
      'temperature': double.parse(temperature.trim()),
      'max_tokens': whole(maxTokens),
      'top_p': double.parse(topP.trim()),
      'top_k': whole(topK),
      'seed': ?whole(seed),
      'n_ctx': ?whole(context),
    };
  }

  /// Sends [text]. In completion mode the model continues it.
  Future<void> send(String text) async {
    final prompt = text.trim();
    if (prompt.isEmpty || generating || settingsProblem != null) return;
    error = null;
    messages.add(ChatMessage(ChatRole.user, prompt));
    final answer = ChatMessage(ChatRole.assistant, '');
    messages.add(answer);
    generating = true;
    _notify();
    final done = _finished = Completer<void>();
    // The answer is the last message; the request is made before it exists.
    final request = _request(prompt);
    if (mode == ChatMode.chat) {
      // Do not send the empty answer being written.
      (request['messages']! as List).removeWhere(
        (m) => (m as Map)['role'] == 'assistant' && m['content'] == '',
      );
    }
    _subscription = backend
        .generate(modelPath, request)
        .listen(
          (event) {
            if (event.text != null) answer.text += event.text!;
            if (event.stats != null) answer.stats = event.stats;
            _notify();
          },
          onError: (Object failure) {
            final problem = failure is AppError
                ? failure
                : AppError(
                    ErrorCode.internalError,
                    'The answer failed.',
                    component: 'chat',
                    details: '$failure',
                  );
            answer.error = problem.message;
            error = problem;
            log?.record(
              'error',
              'chat',
              problem.code.wireName,
              '${problem.diagnosticId} ${problem.details ?? problem.message}',
            );
            done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
    await done.future;
    _subscription = null;
    _finished = null;
    generating = false;
    _notify();
  }

  /// Stops the answer being written; what has arrived stays.
  Future<void> stop() async {
    final subscription = _subscription;
    if (subscription == null) return;
    _subscription = null;
    // send() is waiting for the end of the stream, which will not come now.
    if (_finished?.isCompleted == false) _finished!.complete();
    final last = messages.lastOrNull;
    if (last != null && last.role == ChatRole.assistant) {
      last.stats ??= GenerationStats(tokens: 0, finishReason: 'cancelled');
    }
    generating = false;
    _notify();
    // Cancelling the stream cancels the call, which stops the model.
    await subscription.cancel();
  }

  void clear() {
    if (generating) return;
    messages.clear();
    error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
