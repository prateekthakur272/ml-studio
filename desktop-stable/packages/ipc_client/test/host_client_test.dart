import 'dart:io';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// The Dart client against the real Rust host through its C interface. Needs
/// ML_STUDIO_BRIDGE (the built `libmlstudio_bridge`); skipped without it.
void main() {
  final library = Platform.environment['ML_STUDIO_BRIDGE'];

  test(
    'runs the host\'s commands by name, hears its events and streams a terminal',
    () async {
      final data = Directory.systemTemp.createTempSync('mlshost');
      final place = Directory.systemTemp.createTempSync('mlsplace');
      addTearDown(() {
        data.deleteSync(recursive: true);
        place.deleteSync(recursive: true);
      });
      final host = HostClient.start(library: library!, dataDir: data.path);
      addTearDown(host.close);

      expect(await host.call('list_projects'), isEmpty);

      final heard = host.events.firstWhere(
        (e) => e.name == 'projects://changed',
      );
      final made = await host.call('create_project', {
        'name': 'Faces',
        'location': place.path,
      }) as Map<String, dynamic>;
      expect(made['name'], 'Faces');
      expect(
        File(p.join(place.path, 'Faces', 'projectspec.json')).existsSync(),
        isTrue,
      );
      await heard.timeout(const Duration(seconds: 5));

      final listed = await host.call('list_projects') as List;
      expect(listed.single['name'], 'Faces');

      await expectLater(
        host.call('open_project', {'id': 'nope'}),
        throwsA(
          isA<HostError>().having((e) => e.message, 'message', isNotEmpty),
        ),
      );
      await expectLater(
        host.call('no_such_command'),
        throwsA(isA<HostError>()),
      );

      final terminal = host.openChannel('open_terminal', {
        'projectId': made['id'],
        'rows': 24,
        'cols': 80,
      });
      final id = await terminal.result as String;
      // The shell's first output arrives after the call returned.
      final first = await terminal.items.first.timeout(
        const Duration(seconds: 10),
      );
      expect(first, isA<Map>());
      terminal.close();
      await host.call('kill_process', {'id': id});
    },
    skip: library == null ? 'set ML_STUDIO_BRIDGE to libmlstudio_bridge' : null,
  );
}
