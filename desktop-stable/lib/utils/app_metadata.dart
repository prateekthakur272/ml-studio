import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:package_info_plus/package_info_plus.dart';

/// Version and build of the running app, read from the platform at startup so
/// `version:` in pubspec.yaml stays the single source of truth.
///
/// Call [load] once before anything shows these values.
final class AppMetadata {
  const AppMetadata._();

  /// Shown when the version could not be read.
  static const String unknown = 'dev';

  static const String fallbackBundleId = 'io.github.prateekthakur272.mlstudio';

  static String _version = unknown;
  static String _build = '';
  static String _bundleId = fallbackBundleId;

  /// Never throws: on failure the fallbacks stay.
  static Future<void> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) _version = info.version.trim();
      _build = info.buildNumber.trim();
      _bundleId = _resolveBundleId(info.packageName);
    } on Object {
      // Keep the fallbacks; the version is informational only.
    }
  }

  /// Only a reverse-domain value is a bundle id. Windows and Linux report the
  /// executable or package name instead.
  static String _resolveBundleId(String platformValue) {
    final value = platformValue.trim();
    return RegExp(r'^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$').hasMatch(value)
        ? value
        : fallbackBundleId;
  }

  /// `1.0.0`
  static String get version => _version;

  /// `1.0.0+1`, or just the version when there is no build number.
  static String get full => _build.isEmpty ? _version : '$_version+$_build';

  static String get bundleId => _bundleId;

  @visibleForTesting
  static void debugSet({String? version, String? build}) {
    _version = version ?? _version;
    _build = build ?? _build;
  }

  @visibleForTesting
  static void reset() {
    _version = unknown;
    _build = '';
    _bundleId = fallbackBundleId;
  }
}
