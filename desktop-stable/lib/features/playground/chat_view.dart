import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../components/chips.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import 'chat_controller.dart';
import 'playground_widgets.dart';

/// The playground of a language model: a conversation with settings beside it.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.controller, this.onOpenSettings});

  final ChatController controller;
  final VoidCallback? onOpenSettings;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  ChatController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_follow);
    if (c.signature == null && !c.loading) c.load();
  }

  @override
  void dispose() {
    c.removeListener(_follow);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the newest words in view while an answer is written.
  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && c.generating) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty || c.generating) return;
    _input.clear();
    c.send(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final p = context.pal;
      if (c.loading || (c.signature == null && c.loadError == null)) {
        return Center(
          child: T('Reading the model…', size: 12.5, color: p.muted),
        );
      }
      if (c.loadError case final error?) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              T(error.message, size: 13, maxLines: 6),
              const SizedBox(height: 10),
              Btn(label: 'Try again', onClick: c.load),
              if (widget.onOpenSettings != null) ...[
                const SizedBox(height: 6),
                Btn(
                  label: 'Open Settings',
                  outlined: true,
                  onClick: widget.onOpenSettings,
                ),
              ],
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(p),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: DrawRightBorder(
                    color: p.border,
                    child: Container(color: p.sidebar, child: _settings(p)),
                  ),
                ),
                Expanded(child: _conversation(p)),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _header(Pal p) {
    final llm = c.llm;
    return DrawBottomBorder(
      color: p.border,
      child: Container(
        height: 38,
        color: p.panel,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Icons.chat_bubble_outline_rounded, size: 16, color: p.accent),
            const SizedBox(width: 8),
            const T('Chat', size: 12.5, weight: FontWeight.w600),
            const SizedBox(width: 10),
            Flexible(child: MonoText(c.modelName, size: 12, color: p.muted)),
            const SizedBox(width: 10),
            if (llm != null) ...[
              StatusPill(label: llm.architecture, color: p.accent),
              const SizedBox(width: 6),
              if (llm.contextLength != null)
                StatusPill(
                  label: '${llm.contextLength} tokens of context',
                  color: p.muted,
                ),
            ],
            const Spacer(),
            Segmented<ChatMode>(
              tint: true,
              value: c.mode,
              onChanged: c.generating
                  ? (_) {}
                  : (m) => c.edit(() => c.mode = m),
              items: const [
                SegmentItem(ChatMode.chat, 'Chat'),
                SegmentItem(ChatMode.completion, 'Continue text'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _settings(Pal p) {
    Widget field(
      String label,
      String value,
      void Function(String) set, {
      double? width,
    }) => Labeled(
      label,
      LineField(
        key: ValueKey('chat-$label'),
        value: value,
        width: width,
        onChanged: (v) => c.edit(() => set(v)),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (c.mode == ChatMode.chat)
          Labeled(
            'System prompt',
            LineField(
              key: const ValueKey('chat-system'),
              value: c.system,
              minLines: 3,
              maxLines: 6,
              hint: 'How the model should behave (optional)',
              onChanged: (v) => c.edit(() => c.system = v),
            ),
          ),
        field('Temperature (0 to 2)', c.temperature, (v) => c.temperature = v),
        field('Maximum length (tokens)', c.maxTokens, (v) => c.maxTokens = v),
        FoldSection(
          'MORE',
          summary: 'top p, top k, seed, context',
          // Show them when one is wrong, so the problem can be fixed.
          openAtStart: c.settingsProblem != null,
          children: [
            field('Top p (0 to 1)', c.topP, (v) => c.topP = v),
            field('Top k', c.topK, (v) => c.topK = v),
            field('Seed (empty: random)', c.seed, (v) => c.seed = v),
            field(
              'Context size (empty: default)',
              c.context,
              (v) => c.context = v,
            ),
          ],
        ),
        if (c.settingsProblem case final problem?)
          NoteBox(problem, kind: NoteKind.warning),
        if (c.llm?.hasChatTemplate == false && c.mode == ChatMode.chat)
          const NoteBox(
            'This file does not say how to format a conversation, so it may '
            'be a base model. Try "Continue text".',
          ),
        const SizedBox(height: 8),
        Btn(
          label: 'Clear conversation',
          outlined: true,
          onClick: c.generating || c.messages.isEmpty ? null : c.clear,
        ),
      ],
    );
  }

  Widget _conversation(Pal p) {
    final empty = c.messages.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: empty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      T(
                        c.mode == ChatMode.chat
                            ? 'Say something to start. The model runs on this '
                                  'computer and nothing leaves it.'
                            : 'Write some text and the model will continue it.',
                        size: 12.5,
                        color: p.muted,
                        align: TextAlign.center,
                        maxLines: 3,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final idea
                              in c.mode == ChatMode.chat
                                  ? _chatIdeas
                                  : _continueIdeas)
                            _Idea(idea, onTap: () => _input.text = idea),
                        ],
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: c.messages.length,
                  itemBuilder: (context, i) => _Bubble(c.messages[i]),
                ),
        ),
        DrawTopBorder(
          color: p.border,
          child: Container(
            color: p.panel,
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        meta: true,
                      ): _send,
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        control: true,
                      ): _send,
                    },
                    child: FocusBuilder(
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: fieldDecoration(p, focused: focused),
                        child: TextField(
                          key: const ValueKey('chat-input'),
                          controller: _input,
                          minLines: 2,
                          maxLines: 6,
                          style: TextStyle(color: p.text, fontSize: 13),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            hintText: c.mode == ChatMode.chat
                                ? 'Message (Cmd or Ctrl + Enter to send)'
                                : 'Text to continue (Cmd or Ctrl + Enter)',
                            hintStyle: TextStyle(color: p.muted, fontSize: 13),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                c.generating
                    ? Btn(
                        label: 'Stop',
                        icon: Icons.stop_rounded,
                        primary: true,
                        danger: true,
                        onClick: c.stop,
                      )
                    : Btn(
                        label: c.mode == ChatMode.chat ? 'Send' : 'Continue',
                        icon: Icons.send_rounded,
                        primary: true,
                        onClick: c.settingsProblem == null ? _send : null,
                      ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

const _chatIdeas = [
  'Explain how a neural network learns, in two sentences.',
  'Write a haiku about the sea.',
  'List three uses of a convolutional network.',
];

const _continueIdeas = [
  'Once upon a time',
  'The three main parts of a neural network are',
];

/// A suggestion that fills the message box.
class _Idea extends StatelessWidget {
  const _Idea(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppChip(label: text, onTap: onTap, maxLines: 2, height: 32);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.message);

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final user = message.role == ChatRole.user;
    final stats = message.stats;
    final detail = stats == null
        ? null
        : [
            '${stats.tokens} tokens',
            if (stats.tokensPerSecond != null)
              '${stats.tokensPerSecond!.toStringAsFixed(1)} tokens/s',
            if (stats.firstTokenMs != null)
              'first token ${stats.firstTokenMs!.round()} ms',
            if (stats.finishReason == 'length') 'stopped at the length limit',
            if (stats.finishReason == 'cancelled') 'stopped',
          ].join(' · ');
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: user ? p.accent.withValues(alpha: 0.14) : p.panel,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: p.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              message.text.isEmpty && message.error == null && !user
                  ? '…'
                  : message.text,
              style: TextStyle(color: p.text, fontSize: 13, height: 1.4),
            ),
            if (message.error case final error?) ...[
              const SizedBox(height: 6),
              T(error, size: 12, color: p.warn, maxLines: 6),
            ],
            if (detail != null) ...[
              const SizedBox(height: 6),
              T(detail, size: 11, color: p.muted),
            ],
          ],
        ),
      ),
    );
  }
}
