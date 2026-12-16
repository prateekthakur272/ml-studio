import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/buttons.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';
import '../../utils/app_config.dart';
import '../../utils/app_metadata.dart';
import '../dialogs/app_dialogs.dart';
import '../updates/update_controller.dart';

/// Startup, Updates and About cards for the Settings page.
class PreferencesSections extends StatelessWidget {
  const PreferencesSections({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([services.preferences, services.updates]),
      builder: (context, _) {
        final p = context.pal;
        final settings = services.preferences.settings;
        final updates = services.updates;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Card(
              title: 'Startup',
              children: [
                _ToggleRow(
                  title: 'Reopen the last project',
                  subtitle:
                      'Open the project that was active when you last quit.',
                  value: settings.reopenLastProject,
                  onChanged: (v) => services.preferences.updateSettings(
                    (s) => s.copyWith(reopenLastProject: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Card(
              title: 'Updates',
              children: [
                _ToggleRow(
                  title: 'Check for updates at launch',
                  subtitle:
                      'Contacts github.com once when the app starts to find '
                      'the latest release. Only the app name and version are '
                      'sent. Nothing is installed automatically.',
                  value: settings.checkForUpdatesOnLaunch,
                  onChanged: (v) => services.preferences.updateSettings(
                    (s) => s.copyWith(checkForUpdatesOnLaunch: v),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Btn(
                      icon: Icons.update_rounded,
                      label: updates.checking
                          ? 'Checking…'
                          : 'Check for updates now',
                      onClick: updates.checking
                          ? null
                          : () => AppDialogs.update(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: T(
                        _statusText(updates),
                        size: 12,
                        color: updates.status == UpdateStatus.failed
                            ? p.err
                            : p.muted,
                        maxLines: 2,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Card(
              title: 'About',
              children: [
                T(
                  '${AppConfig.name} ${AppMetadata.full}',
                  size: 13,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 3),
                T(AppConfig.tagline, size: 12, color: p.muted, maxLines: 2),
                const SizedBox(height: 3),
                T(AppConfig.copyright, size: 11, color: p.muted, maxLines: 2),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Btn(
                      icon: Icons.code_rounded,
                      label: 'Developer…',
                      onClick: () => AppDialogs.developer(context),
                    ),
                    Btn(
                      icon: Icons.open_in_new_rounded,
                      label: 'Release notes',
                      outlined: true,
                      onClick: () =>
                          unawaited(services.openUrl(AppConfig.releasesUrl)),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  static String _statusText(UpdateController updates) =>
      switch (updates.status) {
        UpdateStatus.available =>
          'Version ${updates.availableVersion} is available.',
        UpdateStatus.upToDate => 'You are up to date.',
        UpdateStatus.failed => "Couldn't check: ${updates.error}",
        UpdateStatus.checking => 'Checking github.com…',
        UpdateStatus.idle => '',
      };
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          T(title, size: 13.5, weight: FontWeight.w600),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              T(title, size: 12.5, weight: FontWeight.w500),
              const SizedBox(height: 2),
              T(
                subtitle,
                size: 11.5,
                color: p.muted,
                maxLines: 4,
                overflow: TextOverflow.visible,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          label: title,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: p.accent,
          ),
        ),
      ],
    );
  }
}
