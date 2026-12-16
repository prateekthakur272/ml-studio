import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/layout.dart';
import '../../components/modifiers.dart';
import '../../components/text.dart';
import '../../theme/github_icon.dart';
import '../../theme/theme.dart';
import '../../utils/app_config.dart';
import '../../utils/app_metadata.dart';
import '../../utils/issue_report.dart';

/// Author, project links and quick actions.
class DeveloperDialog extends StatelessWidget {
  const DeveloperDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    void open(String url) => unawaited(services.openUrl(url));

    return ModalScaffold(
      title: 'Developer',
      width: 620,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        Btn(
          label: 'Close',
          primary: true,
          height: 32,
          onClick: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.panel,
                    border: Border.all(color: p.border, width: 1.5),
                  ),
                  child: GitHubIcon(size: 32, color: p.text),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const T(
                            AppConfig.vendor,
                            size: 18,
                            weight: FontWeight.w700,
                          ),
                          HoverBuilder(
                            cursor: SystemMouseCursors.click,
                            onTap: () => open(AppConfig.developerUrl),
                            builder: (context, hovered) => _Pill(
                              label: '@${AppConfig.developerHandle}',
                              color: p.accent,
                              strong: hovered,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      T(
                        'Developer of ${AppConfig.name}',
                        size: 12,
                        color: p.muted,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _Pill(
                            label: 'v${AppMetadata.version}',
                            color: p.accent,
                          ),
                          _Pill(label: 'Flutter + Python', color: p.warn),
                          _Pill(label: 'Open source', color: p.ok),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.code_rounded,
                  color: p.accent,
                  title: 'Source code',
                  subtitle: 'Browse the repository',
                  onClick: () => open(AppConfig.repository),
                ),
              ),
              Expanded(
                child: _ActionTile(
                  icon: Icons.star_rounded,
                  color: const Color(0xFFE3B341),
                  title: 'Star on GitHub',
                  subtitle: 'Show your support',
                  onClick: () => open(AppConfig.repository),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _ActionTile(
                  icon: Icons.download_rounded,
                  color: p.ok,
                  title: 'Releases & notes',
                  subtitle: 'Latest builds and changelog',
                  onClick: () => open(AppConfig.releasesUrl),
                ),
              ),
              Expanded(
                child: _ActionTile(
                  icon: Icons.bug_report_outlined,
                  color: p.warn,
                  title: 'Report an issue',
                  subtitle: 'Bugs, ideas and suggestions',
                  onClick: () => open(IssueReport.url().toString()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _LinkCard(label: 'REPOSITORY', url: AppConfig.repository),
          const SizedBox(height: 8),
          _LinkCard(label: 'MORE APPS', url: AppConfig.moreAppsUrl),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.favorite_rounded,
                  size: 14,
                  color: Color(0xFFF778BA),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: T(
                    '${AppConfig.name} is built in the open. Bug reports, '
                    'ideas and pull requests are welcome on GitHub.',
                    color: p.muted,
                    size: 11.5,
                    maxLines: 3,
                    overflow: TextOverflow.visible,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color, this.strong = false});

  final String label;
  final Color color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: strong ? 0.2 : 0.12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: strong ? 1 : 0.3)),
    ),
    child: T(label, size: 10.5, weight: FontWeight.w600, color: color),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onClick,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onClick;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return HoverBuilder(
      cursor: SystemMouseCursors.click,
      onTap: onClick,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: hovered ? p.hover : p.field,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hovered ? color.withValues(alpha: 0.6) : p.border,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: hovered ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(title, size: 12.5, weight: FontWeight.w600, maxLines: 1),
                  const SizedBox(height: 2),
                  T(subtitle, size: 10.5, color: p.muted, maxLines: 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A URL with Copy and Open buttons. Copy confirms briefly.
class _LinkCard extends StatefulWidget {
  const _LinkCard({required this.label, required this.url});

  final String label;
  final String url;

  @override
  State<_LinkCard> createState() => _LinkCardState();
}

class _LinkCardState extends State<_LinkCard> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _copy(AppServices services) {
    unawaited(services.copyText(widget.url));
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(widget.label, color: p.muted, size: 10.5, weight: FontWeight.w600),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(
              left: 10,
              top: 4,
              bottom: 4,
              right: 4,
            ),
            decoration: BoxDecoration(
              color: p.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: MonoText(widget.url, size: 11.5, color: p.text),
                ),
                const SizedBox(width: 8),
                Btn(
                  label: _copied ? 'Copied' : 'Copy',
                  icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                  height: 28,
                  fontSize: 11,
                  onClick: () => _copy(services),
                ),
                const SizedBox(width: 6),
                Btn(
                  label: 'Open',
                  icon: Icons.open_in_new_rounded,
                  height: 28,
                  fontSize: 11,
                  primary: true,
                  onClick: () => unawaited(services.openUrl(widget.url)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
