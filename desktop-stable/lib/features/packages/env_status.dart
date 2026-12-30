import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../components/text.dart';
import '../../theme/theme.dart';

/// The status bar's note on the project's Python environment while the host makes or changes it: a spinner and the
/// host's last line ("Getting Python 3.12…", "Installing torch, onnx…", uv's "Downloading…"), like an IDE's indexing
/// indicator. Nothing is shown otherwise.
class EnvStatus extends StatelessWidget {
  const EnvStatus({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context) {
    final activity = AppServices.of(context).envActivity;
    final p = context.pal;
    return ListenableBuilder(
      listenable: activity,
      builder: (context, _) {
        final line = activity.lineOf(projectId);
        if (line == null) return const SizedBox.shrink();
        return Tooltip(
          message: line.isEmpty ? 'Working on the Python environment' : line,
          child: Row(
            key: const ValueKey('env-status'),
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 12),
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: T(
                  line.isEmpty ? 'Setting up Python…' : line,
                  size: 11,
                  color: p.muted,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
