import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../utils/app_config.dart';

/// Outcome of one update check.
class UpdateResult {
  const UpdateResult({this.version, this.error});

  /// The newer version (`1.0.1`), or null when already up to date.
  final String? version;

  /// Why the latest release could not be found out; null when the check ran.
  final String? error;

  bool get failed => error != null;
  bool get hasUpdate => version != null;
}

/// Finds the latest GitHub release of the app.
///
/// The only data sent is a `User-Agent` of the app name and version.
class UpdateChecker {
  UpdateChecker({
    http.Client Function()? clientFactory,
    this.latestUrl = AppConfig.releasesUrl,
    this.apiUrl = AppConfig.releasesApiUrl,
    this.timeout = const Duration(seconds: 10),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;
  final String latestUrl;
  final String apiUrl;
  final Duration timeout;

  /// Asks GitHub's `releases/latest` web page first: it redirects to the newest
  /// tag and is not limited like the REST API (60 requests an hour per IP).
  /// The API is the fallback.
  Future<UpdateResult> check(String currentVersion) async {
    String? tag;
    var noReleases = false;
    String? problem;
    try {
      final found = await _fromRedirect(currentVersion);
      tag = found.tag;
      noReleases = found.none;
      problem = found.problem;
    } on Object catch (error) {
      problem = _describe(error);
    }
    if (tag == null && !noReleases) {
      try {
        tag = await _fromApi(currentVersion);
        problem = null;
      } on Object catch (error) {
        problem = _describe(error);
      }
    }
    if (tag == null) {
      return UpdateResult(error: noReleases ? null : problem);
    }
    final remote = tag.replaceFirst(RegExp(r'^v'), '');
    return isNewer(remote, currentVersion)
        ? UpdateResult(version: remote)
        : const UpdateResult();
  }

  Map<String, String> _headers(String currentVersion) => {
    'User-Agent': '${AppConfig.name}/$currentVersion',
  };

  Future<({String? tag, bool none, String? problem})> _fromRedirect(
    String currentVersion,
  ) async {
    final client = _clientFactory();
    try {
      final request = http.Request('GET', Uri.parse(latestUrl))
        ..followRedirects = false
        ..headers.addAll(_headers(currentVersion));
      final response = await client.send(request).timeout(timeout);
      await response.stream.drain<void>();
      if (response.statusCode < 300 || response.statusCode >= 400) {
        return (
          tag: null,
          none: false,
          problem: 'GitHub answered ${response.statusCode}',
        );
      }
      final location = response.headers['location'];
      if (location == null) {
        return (tag: null, none: false, problem: 'GitHub sent no release link');
      }
      final path = Uri.parse(location).pathSegments;
      final at = path.lastIndexOf('tag');
      if (at >= 0 && at + 1 < path.length) {
        return (
          tag: Uri.decodeComponent(path[at + 1]),
          none: false,
          problem: null,
        );
      }
      // Redirected to the releases list: nothing is published yet.
      return (tag: null, none: true, problem: null);
    } finally {
      client.close();
    }
  }

  Future<String?> _fromApi(String currentVersion) async {
    final client = _clientFactory();
    try {
      final response = await client
          .get(
            Uri.parse(apiUrl),
            headers: {
              'Accept': 'application/vnd.github+json',
              ..._headers(currentVersion),
            },
          )
          .timeout(timeout);
      if (response.statusCode == 403 || response.statusCode == 429) {
        throw StateError(
          'GitHub is limiting requests from this network, try again later',
        );
      }
      if (response.statusCode != 200) {
        throw StateError('GitHub answered ${response.statusCode}');
      }
      final tag =
          (jsonDecode(response.body) as Map<String, dynamic>)['tag_name'];
      if (tag is! String) throw StateError('GitHub sent no release');
      return tag;
    } finally {
      client.close();
    }
  }

  static String _describe(Object error) => switch (error) {
    StateError() => error.message,
    TimeoutException() => 'GitHub did not answer in time',
    SocketException() || http.ClientException() => 'no connection to GitHub',
    _ => 'unexpected answer from GitHub',
  };

  /// True when [remote] is a higher `major.minor.patch` than [local]. Anything
  /// after a `-` or `+` is ignored, and missing parts count as zero.
  static bool isNewer(String remote, String local) {
    List<int>? parts(String version) {
      final core = version.split(RegExp('[-+]')).first;
      final numbers = core.split('.').map(int.tryParse).toList();
      return numbers.any((n) => n == null || n < 0)
          ? null
          : [...numbers.cast<int>(), 0, 0, 0].take(3).toList();
    }

    final r = parts(remote);
    final l = parts(local);
    // An unreadable version (for example a local "dev" build) is never newer.
    if (r == null || l == null) return false;
    for (var i = 0; i < 3; i++) {
      if (r[i] != l[i]) return r[i] > l[i];
    }
    return false;
  }
}
