import 'dart:io' as io;

import 'app_config.dart';
import 'app_metadata.dart';

/// Builds the link that opens a new GitHub issue with a template.
///
/// Only the app version and operating system are included. The user sees and
/// can edit everything on GitHub before submitting.
final class IssueReport {
  const IssueReport._();

  /// Environment facts, also used by "Copy app info".
  static String environment() {
    final os =
        '${io.Platform.operatingSystem} ${io.Platform.operatingSystemVersion}'
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    return '- ${AppConfig.name} ${AppMetadata.full}\n- OS: $os';
  }

  static String body() => [
    '**What happened?**',
    '',
    '',
    '**What did you expect?**',
    '',
    '',
    '**Steps to reproduce**',
    '1. ',
    '2. ',
    '3. ',
    '',
    '---',
    '**Environment**',
    environment(),
    '',
  ].join('\n');

  static Uri url({String title = ''}) => Uri.parse(AppConfig.issuesUrl).replace(
    queryParameters: {if (title.isNotEmpty) 'title': title, 'body': body()},
  );
}
