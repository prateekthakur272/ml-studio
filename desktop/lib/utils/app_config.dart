/// Fixed identity of the application: name, credits and links shown in the
/// Developer and Settings screens.
///
/// What the running app reports about itself (version, build, bundle id) is
/// read at runtime by `AppMetadata`.
final class AppConfig {
  const AppConfig._();

  static const String name = 'ML Studio';
  static const String vendor = 'Prateek Thakur';
  static const String developerHandle = 'prateekthakur272';
  static const String tagline =
      'A local-first desktop IDE to inspect, run, evaluate and chat with machine-learning models.';
  static const String copyright =
      'Copyright © 2026 $vendor. All rights reserved.';

  static const String repository =
      'https://github.com/$developerHandle/ml-studio';
  static const String developerUrl = 'https://github.com/$developerHandle';
  static const String moreAppsUrl =
      'https://$developerHandle.github.io/github-marketplace/';
  static const String issuesUrl = '$repository/issues/new';

  /// Opened by "Download" in the update dialog. GitHub redirects it to the
  /// newest release, which is also how the update check finds the version.
  static const String releasesUrl = '$repository/releases/latest';

  /// Fallback for the update check when the web redirect cannot be read.
  static const String releasesApiUrl =
      'https://api.github.com/repos/$developerHandle/ml-studio/releases/latest';
}
