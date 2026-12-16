import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/text.dart';
import '../../theme/github_icon.dart';
import '../../theme/theme.dart';
import '../../utils/app_config.dart';
import '../../utils/issue_report.dart';
import '../dialogs/app_dialogs.dart';

/// Status bar buttons after the theme toggle: Developer (right-click for
/// project links), Report an issue, and a download icon while a newer release
/// is known.
class StatusBarExtras extends StatelessWidget {
  const StatusBarExtras({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    final p = context.pal;
    return ListenableBuilder(
      listenable: services.updates,
      builder: (context, _) {
        final version = services.updates.availableVersion;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 4),
            IconBtn(
              key: const ValueKey('about'),
              icon: Icons.info_outline_rounded,
              tooltip: 'About ${AppConfig.name}',
              size: 20,
              iconSize: 13,
              color: p.muted,
              onClick: () => AppDialogs.about(context),
            ),
            const SizedBox(width: 4),
            // A Builder gives the right-click handler the button's own context
            // so the menu opens at the pointer.
            GestureDetector(
              onSecondaryTapUp: (details) =>
                  _showLinks(context, services, details.globalPosition),
              child: IconBtn(
                key: const ValueKey('developer'),
                tooltip: 'Developer (right-click for links)',
                size: 20,
                onClick: () => AppDialogs.developer(context),
                child: GitHubIcon(size: 13, color: p.muted),
              ),
            ),
            const SizedBox(width: 4),
            IconBtn(
              key: const ValueKey('report-issue'),
              icon: Icons.bug_report_outlined,
              tooltip: 'Report an issue',
              size: 20,
              iconSize: 13,
              color: p.muted,
              onClick: () =>
                  unawaited(services.openUrl(IssueReport.url().toString())),
            ),
            if (version != null) ...[
              const SizedBox(width: 4),
              IconBtn(
                key: const ValueKey('update-available'),
                icon: Icons.download_rounded,
                tooltip: 'Update available: $version — click to view',
                size: 20,
                iconSize: 13,
                color: p.accent,
                onClick: () => AppDialogs.update(context, version: version),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _showLinks(
    BuildContext context,
    AppServices services,
    Offset position,
  ) async {
    final p = context.pal;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    PopupMenuEntry<VoidCallback> item(
      String label,
      IconData icon,
      VoidCallback action,
    ) => PopupMenuItem<VoidCallback>(
      value: action,
      height: 30,
      child: Row(
        children: [
          Icon(icon, size: 14, color: p.muted),
          const SizedBox(width: 8),
          Flexible(child: T(label, size: 12, maxLines: 1)),
        ],
      ),
    );
    void open(String url) => unawaited(services.openUrl(url));

    final chosen = await showMenu<VoidCallback>(
      context: context,
      color: p.panel,
      constraints: const BoxConstraints(minWidth: 210, maxWidth: 320),
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        item(
          'Developer…',
          Icons.code_rounded,
          () => AppDialogs.developer(context),
        ),
        item(
          'ML Studio repository',
          Icons.open_in_new_rounded,
          () => open(AppConfig.repository),
        ),
        item(
          'Star on GitHub',
          Icons.star_rounded,
          () => open(AppConfig.repository),
        ),
        item(
          'Releases & changelog',
          Icons.download_rounded,
          () => open(AppConfig.releasesUrl),
        ),
        const PopupMenuDivider(height: 1),
        item(
          'Report an issue…',
          Icons.bug_report_outlined,
          () => open(IssueReport.url().toString()),
        ),
        item(
          'Explore more apps',
          Icons.apps_rounded,
          () => open(AppConfig.moreAppsUrl),
        ),
      ],
    );
    chosen?.call();
  }
}
