import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/log.dart';
import '../core/storage/preferences.dart';
import '../core/updates/update_checker.dart';
import '../features/agents/agents_controller.dart';
import '../features/packages/env_activity.dart';
import '../features/updates/update_controller.dart';
import '../platform/platform.dart';
import 'commands/command_host.dart';
import '../utils/app_metadata.dart';

/// Application-wide services that screens reach through the widget tree, so
/// they need no extra constructor parameters.
class AppServices {
  AppServices({
    required this.preferences,
    required this.updates,
    EnvActivity? envActivity,
    GlobalKey<NavigatorState>? navigatorKey,
    UrlOpener openUrl = openExternalUrl,
    this.copyText = copyToClipboard,
    LogStore? log,
    this.dataDirectory,
    this.reveal = revealPath,
    this.agents,
  }) : envActivity = envActivity ?? EnvActivity.none(),
       navigatorKey = navigatorKey ?? GlobalKey<NavigatorState>(),
       openUrl = ((url) async {
         final opened = await openUrl(url);
         if (!opened) {
           log?.record(
             'warning',
             'platform',
             'LINK_OPEN_FAILED',
             'could not open a link in the browser',
           );
         }
         return opened;
       });

  /// Memory-only preferences and no network use. For tests and previews.
  factory AppServices.inert() {
    final preferences = Preferences.inMemory();
    return AppServices(
      preferences: preferences,
      updates: UpdateController(
        checker: UpdateChecker(),
        preferences: preferences,
        currentVersion: () => AppMetadata.version,
      ),
    );
  }

  final Preferences preferences;
  final UpdateController updates;

  /// The agents' server (Settings → Agents, and the questions it raises); null where the host is not running.
  final AgentsController? agents;

  /// What the host is doing to Python environments, for the status bar.
  final EnvActivity envActivity;

  /// Every command, and the code that runs it.
  final CommandHost commands = CommandHost();

  /// Where settings, logs and the project database live; null in tests.
  final Directory? dataDirectory;
  final Future<bool> Function(String path) reveal;

  /// Lets menus and background events open dialogs without a widget context.
  final GlobalKey<NavigatorState> navigatorKey;
  final UrlOpener openUrl;
  final Future<void> Function(String text) copyText;

  /// The services above [context]. Does not rebuild when they change.
  static AppServices of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppServicesScope>();
    assert(scope != null, 'No AppServicesScope above this widget');
    return scope!.services;
  }
}

class AppServicesScope extends InheritedWidget {
  const AppServicesScope({
    super.key,
    required this.services,
    required super.child,
  });

  final AppServices services;

  @override
  bool updateShouldNotify(AppServicesScope oldWidget) =>
      services != oldWidget.services;
}
