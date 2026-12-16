import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';

import 'support.dart';

http.Response _redirect(String tag) => http.Response(
  '',
  302,
  headers: {'location': 'https://github.com/o/r/releases/tag/$tag'},
);

void main() {
  group('version comparison', () {
    test('compares major, minor and patch numerically', () {
      expect(UpdateChecker.isNewer('1.0.1', '1.0.0'), isTrue);
      expect(UpdateChecker.isNewer('1.10.0', '1.9.9'), isTrue);
      expect(UpdateChecker.isNewer('2.0.0', '1.99.99'), isTrue);
      expect(UpdateChecker.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(UpdateChecker.isNewer('1.0.0', '1.0.1'), isFalse);
      expect(UpdateChecker.isNewer('0.9.0', '1.0.0'), isFalse);
    });

    test('ignores pre-release and build suffixes, and missing parts', () {
      expect(UpdateChecker.isNewer('1.1', '1.0.5'), isTrue);
      expect(UpdateChecker.isNewer('1.0.1-beta', '1.0.0+7'), isTrue);
      expect(UpdateChecker.isNewer('1', '1.0.0'), isFalse);
    });

    test('an unreadable version is never newer', () {
      expect(UpdateChecker.isNewer('nightly', '1.0.0'), isFalse);
      expect(UpdateChecker.isNewer('1.0.0', 'dev'), isFalse);
      expect(UpdateChecker.isNewer('1.-2.0', '1.0.0'), isFalse);
    });
  });

  group('UpdateChecker', () {
    test('reads the newest tag from the releases redirect', () async {
      final requests = <http.BaseRequest>[];
      final checker = UpdateChecker(
        clientFactory: () => MockClient((request) async {
          requests.add(request);
          return _redirect('v1.2.0');
        }),
      );
      final result = await checker.check('1.0.0');
      expect(result.version, '1.2.0');
      expect(requests, hasLength(1));
      // Only the app name and version identify the request.
      expect(requests.single.headers['User-Agent'], 'ML Studio/1.0.0');
      expect(requests.single.headers.keys.map((k) => k.toLowerCase()), [
        'user-agent',
      ]);
    });

    test('reports up to date when the latest tag is not newer', () async {
      final checker = UpdateChecker(
        clientFactory: () => MockClient((_) async => _redirect('v1.0.0')),
      );
      final result = await checker.check('1.0.0');
      expect(result.hasUpdate, isFalse);
      expect(result.failed, isFalse);
    });

    test('no published release is not an error and skips the API', () async {
      var calls = 0;
      final checker = UpdateChecker(
        clientFactory: () => MockClient((_) async {
          calls++;
          return http.Response(
            '',
            302,
            headers: {'location': 'https://github.com/o/r/releases'},
          );
        }),
      );
      final result = await checker.check('1.0.0');
      expect(result.hasUpdate, isFalse);
      expect(result.failed, isFalse);
      expect(calls, 1);
    });

    test('falls back to the REST API when the web page fails', () async {
      final checker = UpdateChecker(
        clientFactory: () => MockClient((request) async {
          if (request.url.host == 'api.github.com') {
            return http.Response('{"tag_name": "v3.0.0"}', 200);
          }
          return http.Response('boom', 500);
        }),
      );
      expect((await checker.check('1.0.0')).version, '3.0.0');
    });

    test('explains rate limiting, bad answers and no connection', () async {
      Future<UpdateResult> check(http.Client Function() factory) =>
          UpdateChecker(clientFactory: factory).check('1.0.0');

      final limited = await check(
        () => MockClient(
          (r) async => r.url.host == 'api.github.com'
              ? http.Response('', 403)
              : http.Response('', 500),
        ),
      );
      expect(limited.error, contains('limiting requests'));

      final garbage = await check(
        () => MockClient(
          (r) async => r.url.host == 'api.github.com'
              ? http.Response('{"no_tag": 1}', 200)
              : http.Response('', 500),
        ),
      );
      expect(garbage.error, 'GitHub sent no release');

      final offline = await check(
        () => MockClient((_) async => throw const SocketException('down')),
      );
      expect(offline.error, 'no connection to GitHub');
      expect(offline.hasUpdate, isFalse);
    });

    test('a hung connection times out', () async {
      final checker = UpdateChecker(
        timeout: const Duration(milliseconds: 50),
        clientFactory: () => MockClient(
          (_) => Future.delayed(
            const Duration(seconds: 5),
            () => _redirect('v9.0.0'),
          ),
        ),
      );
      final result = await checker.check('1.0.0');
      expect(result.error, 'GitHub did not answer in time');
    });
  });

  group('UpdateController', () {
    late Preferences prefs;
    late LogStore log;
    setUp(() {
      prefs = Preferences.inMemory(
        settings: const AppSettings(), // update check on
      );
      log = LogStore();
    });

    UpdateController controller(String? tag, {String version = '1.0.0'}) =>
        UpdateController(
          checker: UpdateChecker(clientFactory: releaseClient(tag)),
          preferences: prefs,
          currentVersion: () => version,
          log: log,
        );

    test('the launch check announces a new version once', () async {
      final updates = controller('v1.1.0');
      expect(await updates.checkOnLaunch(), '1.1.0');
      expect(updates.status, UpdateStatus.available);

      updates.dismiss('1.1.0');
      expect(prefs.state.dismissedUpdateVersion, '1.1.0');
      expect(await updates.checkOnLaunch(), isNull);
      // Still known, so the status bar keeps showing it.
      expect(updates.availableVersion, '1.1.0');
      expect(updates.dismissed, isTrue);
    });

    test('a newer release than the dismissed one is announced again', () async {
      prefs.updateState(
        (s) => s.copyWith(dismissedUpdateVersion: () => '1.1.0'),
      );
      expect(await controller('v1.2.0').checkOnLaunch(), '1.2.0');
    });

    test('the launch check does nothing when the setting is off', () async {
      prefs.updateSettings((s) => s.copyWith(checkForUpdatesOnLaunch: false));
      final updates = controller('v9.0.0');
      expect(await updates.checkOnLaunch(), isNull);
      expect(updates.status, UpdateStatus.idle);
    });

    test('a manual check forgets an earlier "Later"', () async {
      prefs.updateState(
        (s) => s.copyWith(dismissedUpdateVersion: () => '1.1.0'),
      );
      final updates = controller('v1.1.0');
      await updates.check(manual: true);
      expect(prefs.state.dismissedUpdateVersion, isNull);
      expect(updates.dismissed, isFalse);
    });

    test('up to date clears a previously known update', () async {
      final updates = controller('v1.0.0');
      await updates.check();
      expect(updates.status, UpdateStatus.upToDate);
      expect(updates.availableVersion, isNull);
    });

    test('failure is recorded and logged, not thrown', () async {
      final updates = UpdateController(
        checker: UpdateChecker(
          clientFactory: () =>
              MockClient((_) async => throw const SocketException('x')),
        ),
        preferences: prefs,
        currentVersion: () => '1.0.0',
        log: log,
      );
      expect(await updates.checkOnLaunch(), isNull);
      expect(updates.status, UpdateStatus.failed);
      expect(updates.error, 'no connection to GitHub');
      expect(log.lines.any((l) => l.contains('UPDATE_CHECK_FAILED')), isTrue);
    });

    test('a second check while one runs does not start another', () async {
      var calls = 0;
      final updates = UpdateController(
        checker: UpdateChecker(
          clientFactory: () => MockClient((_) async {
            calls++;
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return _redirect('v1.1.0');
          }),
        ),
        preferences: prefs,
        currentVersion: () => '1.0.0',
      );
      await Future.wait([updates.check(), updates.check()]);
      expect(calls, 1);
    });
  });
}
