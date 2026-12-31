import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('without the host library the runtime says what is missing', () async {
    final manager = WorkerManager(null);
    await manager.start();
    expect(manager.state, WorkerState.failed);
    expect(manager.error!.code, ErrorCode.dependencyMissing);
    expect(manager.client, isNull);
    expect(manager.processId, isNull);
    await manager.dispose();
  });

  test('finds the host library beside the app or in a developer build', () {
    final directory = Directory.systemTemp.createTempSync('mlsfind');
    addTearDown(() => directory.deleteSync(recursive: true));
    final name = Platform.isMacOS
        ? 'libmlstudio_bridge.dylib'
        : Platform.isWindows
        ? 'mlstudio_bridge.dll'
        : 'libmlstudio_bridge.so';
    String? find({String? beside, List<String> from = const []}) =>
        discoverHostLibrary(
          searchFrom: from,
          executableDirectory: beside,
          environment: {},
        );
    String place(String relative) =>
        (File('${directory.path}/$relative')..createSync(recursive: true)).path;

    expect(find(from: [directory.path]), isNull);
    final built = place(
      p.joinAll(['crates', 'studio-bridge', 'target', 'debug', name]),
    );
    expect(find(from: ['${directory.path}/a/b']), built);
    // With both built, a developer's run takes the debug one.
    final both = Directory.systemTemp.createTempSync('mlsboth');
    addTearDown(() => both.deleteSync(recursive: true));
    for (final profile in ['debug', 'release']) {
      final library = File(
        p.joinAll([
          both.path,
          'crates',
          'studio-bridge',
          'target',
          profile,
          name,
        ]),
      )..createSync(recursive: true);
      expect(library.existsSync(), isTrue);
    }
    expect(
      discoverHostLibrary(searchFrom: [both.path], environment: {}),
      p.joinAll([
        both.path,
        'crates',
        'studio-bridge',
        'target',
        'debug',
        name,
      ]),
    );
    // A release build searches no parent folders.
    expect(find(), isNull);
    final bundled = place('App/Contents/Frameworks/$name');
    expect(find(beside: '${directory.path}/App/Contents/MacOS'), bundled);
    // The environment names it explicitly.
    expect(
      discoverHostLibrary(
        searchFrom: const [],
        environment: {'ML_STUDIO_BRIDGE': built},
      ),
      built,
    );
  });

  test('the project of a path is the nearest folder with a project file', () {
    final directory = Directory.systemTemp.createTempSync('mlsroot');
    addTearDown(() => directory.deleteSync(recursive: true));
    final project = Directory(p.join(directory.path, 'proj', 'sub'))
      ..createSync(recursive: true);
    File(p.join(directory.path, 'proj', 'projectspec.json'))
        .writeAsStringSync('');
    expect(
      HostProjects.rootOf(p.join(project.path, 'a.ipynb')),
      p.join(directory.path, 'proj'),
    );
    final other = Directory(p.join(directory.path, 'plain'))..createSync();
    expect(HostProjects.rootOf(other.path), other.path);
  });

  test('the bundled resources are where each platform puts them, and null without them', () {
    expect(
      bundledResources(
        '/A.app/Contents/MacOS/A',
        macOS: true,
        exists: (path) => path == '/A.app/Contents/Resources/service',
      ),
      '/A.app/Contents/Resources',
    );
    expect(
      bundledResources(
        '/opt/app/a',
        macOS: false,
        exists: (path) => path == '/opt/app/data/mlstudio/service',
      ),
      '/opt/app/data/mlstudio',
    );
    expect(
      bundledResources('/opt/app/a', macOS: false, exists: (_) => false),
      isNull,
    );
  });
}
