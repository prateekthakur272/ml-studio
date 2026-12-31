import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../playground/playground_widgets.dart' show CheckRow, NoteBox, NoteKind;
import '../settings/preferences_sections.dart' show SettingsCard;
import 'agents_controller.dart';

String _clientLine(String id) => id;

/// The command that adds the server to Claude Code.
String claudeCodeCommand(AgentsStatus s) =>
    'claude mcp add --transport http mlstudio ${s.url ?? 'http://127.0.0.1:47619/mcp'} '
    '--header "Authorization: Bearer ${s.token}"';

/// The entry for a client that starts programs (Claude Desktop and most editors): the program that passes its messages
/// to the running app.
String stdioConfig(AgentsStatus s, {String program = 'mlstudio-mcp'}) =>
    '{\n'
    '  "mcpServers": {\n'
    '    "mlstudio": {\n'
    '      "command": "$program",\n'
    '      "args": ["--data-dir", "${s.dataDir}"]\n'
    '    }\n'
    '  }\n'
    '}';

/// Settings → Agents: switching the server on, how to connect, who is connected, what was allowed, what was asked.
class AgentsCard extends StatelessWidget {
  const AgentsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    final agents = services.agents;
    if (agents == null) {
      return const SettingsCard(
        title: 'Agents',
        children: [NoteBox('Agents are not available in this build.')],
      );
    }
    return ListenableBuilder(
      listenable: agents,
      builder: (context, _) {
        final s = agents.status;
        final p = context.pal;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsCard(
              title: 'Let an agent use ML Studio',
              trailing: StatusPill(
                label: s.enabled ? 'On' : 'Off',
                color: s.enabled ? p.ok : p.muted,
                dot: true,
              ),
              children: [
                T(
                  'An agent such as Claude Code connects to this app over the '
                  'Model Context Protocol and works on your projects: it can '
                  'read files, datasets, models and run results, and it asks '
                  'you here before it writes a file, starts a run or runs '
                  'code. It cannot widen what a project may touch; granting '
                  'access stays yours. The server listens on this computer '
                  'only and needs the token below.',
                  size: 12,
                  color: p.muted,
                  maxLines: 8,
                ),
                const SizedBox(height: 12),
                CheckRow(
                  key: const ValueKey('agents-enabled'),
                  label: 'Allow agents to connect',
                  subtitle: 'Off by default; remembered for the next start.',
                  value: s.enabled,
                  onChanged: agents.setEnabled,
                ),
                if (s.problem != null)
                  NoteBox(s.problem!, kind: NoteKind.error),
                if (agents.error != null)
                  NoteBox(agents.error!, kind: NoteKind.error),
              ],
            ),
            if (s.enabled) ...[
              const SizedBox(height: 16),
              _Connect(status: s, agents: agents),
              const SizedBox(height: 16),
              _Allowed(status: s, agents: agents),
              const SizedBox(height: 16),
              _Activity(status: s),
            ],
          ],
        );
      },
    );
  }
}

class _Snippet extends StatelessWidget {
  const _Snippet({required this.title, required this.text, required this.id});

  final String title;
  final String text;
  final String id;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: T(title, size: 12, weight: FontWeight.w600)),
            Btn(
              key: ValueKey('copy-$id'),
              icon: Icons.copy_rounded,
              label: 'Copy',
              outlined: true,
              onClick: () => services.copyText(text),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.highest,
            borderRadius: BorderRadius.circular(kRadiusControl),
          ),
          child: SelectableText(
            text,
            style: TextStyle(
              fontFamily: kMonoFontFamily,
              fontSize: 11.5,
              color: p.text,
            ),
          ),
        ),
      ],
    );
  }
}

class _Connect extends StatelessWidget {
  const _Connect({required this.status, required this.agents});

  final AgentsStatus status;
  final AgentsController agents;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    return SettingsCard(
      title: 'Connect',
      children: [
        T('Address: ${status.url}', size: 12, color: p.muted),
        const SizedBox(height: 12),
        _Snippet(
          id: 'claude-code',
          title: 'Claude Code (run in a terminal)',
          text: claudeCodeCommand(status),
        ),
        const SizedBox(height: 14),
        _Snippet(
          id: 'stdio',
          title: 'Claude Desktop and other programs (mlstudio-mcp)',
          text: stdioConfig(status),
        ),
        const SizedBox(height: 10),
        T(
          'The token is the only credential: anyone who has it and runs on '
          'this computer can read your projects. Make a new one if it leaked; '
          'agents using the old one are refused.',
          size: 11.5,
          color: p.muted,
          maxLines: 4,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Btn(
              key: const ValueKey('copy-token'),
              icon: Icons.key_rounded,
              label: 'Copy token',
              outlined: true,
              onClick: () => services.copyText(status.token),
            ),
            Btn(
              key: const ValueKey('rotate-token'),
              icon: Icons.refresh_rounded,
              label: 'Make a new token',
              outlined: true,
              onClick: agents.rotateToken,
            ),
          ],
        ),
      ],
    );
  }
}

class _Allowed extends StatelessWidget {
  const _Allowed({required this.status, required this.agents});

  final AgentsStatus status;
  final AgentsController agents;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SettingsCard(
      title: 'Allowed without asking',
      children: [
        if (status.always.isEmpty)
          T(
            'Nothing. Every change an agent makes asks you first; choose '
            '“Always for this project” in the question to skip it for one tool.',
            size: 12,
            color: p.muted,
            maxLines: 4,
          ),
        for (final grant in status.always)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: T('${grant.tool} in ${grant.project}', size: 12.5),
                ),
                Btn(
                  key: ValueKey('revoke-${grant.tool}'),
                  label: 'Take back',
                  flat: true,
                  onClick: () => agents.revoke(grant),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Activity extends StatelessWidget {
  const _Activity({required this.status});

  final AgentsStatus status;

  Color _color(Pal p, String outcome) => switch (outcome) {
    'denied' => p.warn,
    'error' || 'invalid' => p.err,
    _ => p.muted,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SettingsCard(
      title: 'Activity',
      children: [
        T(
          status.clients.isEmpty
              ? 'No agent is connected.'
              : 'Connected: ${status.clients.map(_clientLine).join(', ')}',
          size: 12,
          color: p.muted,
        ),
        const SizedBox(height: 8),
        if (status.log.isEmpty)
          T('Nothing asked yet.', size: 12, color: p.muted),
        for (final call in status.log.take(12))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: T(
                    '${call.at.hour.toString().padLeft(2, '0')}:'
                    '${call.at.minute.toString().padLeft(2, '0')}:'
                    '${call.at.second.toString().padLeft(2, '0')}',
                    size: 11.5,
                    color: p.muted,
                  ),
                ),
                Expanded(child: T(call.tool, size: 12.5)),
                T(call.outcome, size: 11.5, color: _color(p, call.outcome)),
              ],
            ),
          ),
      ],
    );
  }
}
