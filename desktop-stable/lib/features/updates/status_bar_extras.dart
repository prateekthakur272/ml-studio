import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/context_menu.dart';
import '../../components/buttons.dart';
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
    void open(String url) => unawaited(services.openUrl(url));

    await showContextMenu(context, position, [
      MenuAction(
        'Developer…',
        Icons.code_rounded,
        () => AppDialogs.developer(context),
      ),
      MenuAction(
        'ML Studio repository',
        Icons.open_in_new_rounded,
        () => open(AppConfig.repository),
      ),
      MenuAction(
        'Star on GitHub',
        Icons.star_rounded,
        () => open(AppConfig.repository),
      ),
      MenuAction(
        'Releases & changelog',
        Icons.download_rounded,
        () => open(AppConfig.releasesUrl),
      ),
      menuDivider,
      MenuAction(
        'Report an issue…',
        Icons.bug_report_outlined,
        () => open(IssueReport.url().toString()),
      ),
      MenuAction(
        'Explore more apps',
        Icons.apps_rounded,
        () => open(AppConfig.moreAppsUrl),
      ),
    ]);
  }
}
