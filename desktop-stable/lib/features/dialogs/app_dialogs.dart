import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import 'about_dialog.dart';
import 'developer_dialog.dart';
import 'shortcuts_dialog.dart';
import 'update_dialog.dart';

/// Opens app-level dialogs from any widget, or from a menu through the
/// navigator key (which has no widget context of its own).
class AppDialogs {
  const AppDialogs._();

  static Future<void> about(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const AboutAppDialog(),
  );

  static Future<void> developer(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const DeveloperDialog(),
  );

  static Future<void> shortcutsFrom(AppServices services) async {
    final context = services.navigatorKey.currentContext;
    if (context == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => const ShortcutsDialog(),
    );
  }

  /// With [version], announces a known update; without, runs a check.
  static Future<void> update(BuildContext context, {String? version}) =>
      showDialog<void>(
        context: context,
        barrierDismissible: version == null,
        builder: (_) => UpdateDialog(version: version),
      );

  /// For callers without a context. Does nothing before the first frame.
  static Future<void> aboutFrom(AppServices services) async {
    final context = services.navigatorKey.currentContext;
    if (context != null) await about(context);
  }

  static Future<void> developerFrom(AppServices services) async {
    final context = services.navigatorKey.currentContext;
    if (context != null) await developer(context);
  }

  static Future<void> updateFrom(
    AppServices services, {
    String? version,
  }) async {
    final context = services.navigatorKey.currentContext;
    if (context != null) await update(context, version: version);
  }
}
