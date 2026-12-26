/// The events of `InferenceService.Generate` (docs/architecture/playground.md).
library;

import 'playground_models.dart' show decodeJsonObject;

class GenerationStats {
  const GenerationStats({
    required this.tokens,
    required this.finishReason,
    this.totalMs,
    this.firstTokenMs,
    this.tokensPerSecond,
    this.contextUsed,
  });

  factory GenerationStats.fromJson(Map<String, Object?> j) => GenerationStats(
    tokens: (j['tokens'] as num?)?.toInt() ?? 0,
    finishReason: j['finish_reason'] as String? ?? 'stop',
    totalMs: (j['total_ms'] as num?)?.toDouble(),
    firstTokenMs: (j['first_token_ms'] as num?)?.toDouble(),
    tokensPerSecond: (j['tokens_per_second'] as num?)?.toDouble(),
    contextUsed: (j['context_used'] as num?)?.toInt(),
  );

  final int tokens;

  /// `stop` (the model ended), `length` (the limit was reached) or `cancelled`.
  final String finishReason;
  final double? totalMs;
  final double? firstTokenMs;
  final double? tokensPerSecond;
  final int? contextUsed;
}

/// A piece of the answer, or its end.
class GenerationEvent {
  const GenerationEvent({this.text, this.stats});

  factory GenerationEvent.parse(String json) {
    final m = decodeJsonObject(json);
    return m['event'] == 'done'
        ? GenerationEvent(
            stats: GenerationStats.fromJson(
              (m['stats'] as Map).cast<String, Object?>(),
            ),
          )
        : GenerationEvent(text: m['text'] as String? ?? '');
  }

  final String? text;
  final GenerationStats? stats;
}
