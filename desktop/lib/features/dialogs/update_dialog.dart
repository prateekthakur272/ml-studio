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
import '../updates/update_controller.dart';

/// Shows an update that is already known, or runs a check and shows its
/// outcome (when [version] is null).
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, this.version});

  final String? version;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  late final AppServices _services = AppServices.of(context);

  UpdateController get _updates => _services.updates;

  @override
  void initState() {
    super.initState();
    if (widget.version == null) {
      // After the first frame so the dialog is built before it changes state.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_updates.check(manual: true)),
      );
    }
  }

  void _close({bool later = false}) {
    final version = _updates.availableVersion ?? widget.version;
    if (later && version != null) _updates.dismiss(version);
    Navigator.of(context).pop();
  }

  void _download(String version) {
    Navigator.of(context).pop();
    unawaited(_services.openUrl(AppConfig.releasesUrl));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _updates,
      builder: (context, _) {
        final p = context.pal;
        final known = widget.version;
        final status = known != null ? UpdateStatus.available : _updates.status;
        final version = known ?? _updates.availableVersion;

        final (String title, String body) = switch (status) {
          UpdateStatus.available => (
            'Version $version is now available',
            'You are running ${AppMetadata.version}. Open the GitHub '
                'releases page to download the latest build.',
          ),
          UpdateStatus.failed => (
            "Couldn't check for updates",
            _updates.error ?? 'Unknown problem.',
          ),
          UpdateStatus.upToDate => (
            '${AppConfig.name} is up to date',
            'You are running the latest version (${AppMetadata.version}).',
          ),
          UpdateStatus.checking || UpdateStatus.idle => (
            'Checking for updates…',
            'Asking github.com for the latest release.',
          ),
        };

        final kind = switch (status) {
          UpdateStatus.available => IllustrationKind.update,
          UpdateStatus.upToDate => IllustrationKind.success,
          UpdateStatus.failed =>
            (_updates.error ?? '').contains('connection')
                ? IllustrationKind.offline
                : IllustrationKind.error,
          UpdateStatus.checking ||
          UpdateStatus.idle => IllustrationKind.working,
        };

        return ModalScaffold(
          title: status == UpdateStatus.available
              ? 'Update available'
              : 'Check for updates',
          width: 440,
          onClose: () => _close(later: status == UpdateStatus.available),
          actions: [
            if (status == UpdateStatus.available) ...[
              Btn(label: 'Later', onClick: () => _close(later: true)),
              Btn(
                label: 'Download $version',
                primary: true,
                onClick: () => _download(version!),
              ),
            ] else
              Btn(label: 'Close', primary: true, onClick: _close),
          ],
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Illustration(kind, size: 84),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(title, size: 14, weight: FontWeight.w600),
                    const SizedBox(height: 6),
                    T(
                      body,
                      color: p.muted,
                      size: 12,
                      maxLines: 6,
                      overflow: TextOverflow.visible,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
