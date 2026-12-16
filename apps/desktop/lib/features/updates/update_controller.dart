// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../../core/log.dart';
import '../../core/storage/preferences.dart';
import '../../core/updates/update_checker.dart';

enum UpdateStatus { idle, checking, upToDate, available, failed }

/// State of the update check, shared by the dialog, Settings and status bar.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required UpdateChecker checker,
    required Preferences preferences,
    required String Function() currentVersion,
    LogStore? log,
  }) : _checker = checker,
       _preferences = preferences,
       _currentVersion = currentVersion,
       _log = log;

  final UpdateChecker _checker;
  final Preferences _preferences;
  final String Function() _currentVersion;
  final LogStore? _log;

  UpdateStatus status = UpdateStatus.idle;

  /// Set while a newer release is known, even if the user chose "Later".
  String? availableVersion;
  String? error;
  DateTime? lastChecked;

  bool get checking => status == UpdateStatus.checking;

  /// Whether the user already chose "Later" for the available version.
  bool get dismissed =>
      availableVersion != null &&
      _preferences.state.dismissedUpdateVersion == availableVersion;

  /// Runs one check. [manual] forgets an earlier "Later", because the user
  /// asked to see the result.
  Future<UpdateResult> check({bool manual = false}) async {
    if (checking) return UpdateResult(version: availableVersion, error: error);
    if (manual) {
      _preferences.updateState(
        (s) => s.copyWith(dismissedUpdateVersion: () => null),
      );
    }
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();

    final result = await _checker.check(_currentVersion());
    lastChecked = DateTime.now();
    if (result.failed) {
      status = UpdateStatus.failed;
      error = result.error;
      _log?.record('warning', 'updates', 'UPDATE_CHECK_FAILED', result.error!);
    } else if (result.hasUpdate) {
      status = UpdateStatus.available;
      availableVersion = result.version;
      _log?.record('info', 'updates', 'UPDATE_AVAILABLE', result.version!);
    } else {
      status = UpdateStatus.upToDate;
      availableVersion = null;
    }
    notifyListeners();
    return result;
  }

  /// The launch check. Returns the version to announce, or null when the
  /// setting is off, nothing is newer, the check failed, or the user already
  /// chose "Later" for it.
  Future<String?> checkOnLaunch() async {
    if (!_preferences.settings.checkForUpdatesOnLaunch) return null;
    await check();
    return status == UpdateStatus.available && !dismissed
        ? availableVersion
        : null;
  }

  /// Remembers "Later" for [version]; the status bar still shows it.
  void dismiss(String version) {
    _preferences.updateState(
      (s) => s.copyWith(dismissedUpdateVersion: () => version),
    );
    notifyListeners();
  }
}
