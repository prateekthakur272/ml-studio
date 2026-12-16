import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/illustrations.dart';
import '../../components/layout.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../../utils/app_config.dart';
import '../../utils/app_metadata.dart';
import '../../utils/issue_report.dart';
import 'app_dialogs.dart';

/// Name, version, credits and environment details for support requests.
class AboutAppDialog extends StatelessWidget {
  const AboutAppDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final services = AppServices.of(context);
    return ModalScaffold(
      title: 'About ${AppConfig.name}',
      width: 540,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        Btn(
          label: 'Copy app info',
          icon: Icons.copy_rounded,
          onClick: () => unawaited(
            services.copyText(
              '${IssueReport.environment()}\n- Bundle: ${AppMetadata.bundleId}',
            ),
          ),
        ),
        Btn(
          label: 'Developer…',
          onClick: () {
            Navigator.of(context).pop();
            AppDialogs.developer(context);
          },
        ),
        Btn(
          label: 'Close',
          primary: true,
          onClick: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(child: Illustration(IllustrationKind.brand, size: 110)),
          const SizedBox(height: 8),
          T(
            '${AppConfig.name} ${AppMetadata.full}',
            size: 16,
            weight: FontWeight.w700,
          ),
          const SizedBox(height: 4),
          T(AppConfig.tagline, size: 12.5, color: p.muted, maxLines: 3),
          const SizedBox(height: 12),
          MonoText(AppMetadata.bundleId, size: 11.5, color: p.muted),
          const SizedBox(height: 12),
          T(AppConfig.copyright, size: 11, color: p.muted, maxLines: 2),
        ],
      ),
    );
  }
}
