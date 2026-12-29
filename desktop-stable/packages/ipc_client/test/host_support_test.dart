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
    File(p.join(directory.path, 'proj', 'mlstudio.yaml')).writeAsStringSync('');
    expect(
      HostProjects.rootOf(p.join(project.path, 'a.ipynb')),
      p.join(directory.path, 'proj'),
    );
    final other = Directory(p.join(directory.path, 'plain'))..createSync();
    expect(HostProjects.rootOf(other.path), other.path);
  });
}
