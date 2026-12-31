import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

import 'host_client.dart';

/// The host's failure as the app's own error type. The host's message is
/// written for people, so it is passed on as it is.
AppError appErrorOf(Object error, {required String component}) {
  if (error is AppError) return error;
  if (error is HostError) {
    final code = ErrorCode.values.firstWhere(
      (c) => c.wireName == error.code,
      orElse: () => switch (error.code) {
        'INVALID_REQUEST' ||
        'NOT_FOUND' ||
        'ALREADY_EXISTS' => ErrorCode.invalidRequest,
        'TOOL_MISSING' => ErrorCode.dependencyMissing,
        'CANCELLED' => ErrorCode.taskCancelled,
        _ => ErrorCode.internalError,
      },
    );
    return AppError(
      code,
      error.message,
      component: component,
      details: error.details == null ? null : '${error.details}',
      recoverable: true,
    );
  }
  return AppError(ErrorCode.internalError, '$error', component: component);
}

/// Where the host library is: `ML_STUDIO_BRIDGE`; beside the app (a packaged
/// app, including a macOS bundle's `Frameworks` and a Linux bundle's `lib`); and, walking up from
/// [searchFrom], for a developer build in `crates/studio-bridge/target/`.
/// Release builds pass no [searchFrom], so nothing planted in a parent folder
/// is ever loaded.
String? discoverHostLibrary({
  required Iterable<String> searchFrom,
  String? executableDirectory,
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  final name = Platform.isWindows
      ? 'mlstudio_bridge.dll'
      : Platform.isMacOS
      ? 'libmlstudio_bridge.dylib'
      : 'libmlstudio_bridge.so';
  final candidates = <String>[
    ?env['ML_STUDIO_BRIDGE'],
    if (executableDirectory != null) ...[
      p.join(executableDirectory, name),
      p.join(executableDirectory, 'lib', name),
      p.join(p.dirname(executableDirectory), 'Frameworks', name),
    ],
  ];
  for (final start in searchFrom) {
    var directory = p.absolute(start);
    while (true) {
      // Debug first: a developer's own debug build knows where the repository's runtime is; a release library (made
      // when packaging) does not, and would hide the change they just made.
      for (final profile in const ['debug', 'release']) {
        candidates.add(
          p.join(directory, 'crates', 'studio-bridge', 'target', profile, name),
        );
      }
      final parent = p.dirname(directory);
      if (parent == directory) break;
      directory = parent;
    }
  }
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// Tells the host which folder a path belongs to. The app has its own list of
/// projects; the host keeps its own (with the permissions and approvals of each),
/// so a folder is registered with it the first time something needs it.
class HostProjects {
  HostProjects(this._host);

  final HostClient _host;

  /// The folder of the project in front (what the app shows now); null when none.
  String? current;

  /// The host's id for the project in front.
  Future<String> currentId() {
    final root = current;
    if (root == null) {
      throw AppError(
        ErrorCode.invalidRequest,
        'Open a project first.',
        component: 'host',
        recoverable: true,
      );
    }
    return idOf(root);
  }

  final _allowed = <String>{};

  /// Lets the project read a file or folder the person chose in the app (a model, a result): the host asks for that
  /// before it reads outside the project, and choosing it is the answer. Inside the project nothing is needed.
  Future<void> allow(String projectId, String path) async {
    if (!path.startsWith('/') && !RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path)) {
      return;
    }
    final key = '$projectId\u0000$path';
    if (_allowed.contains(key)) return;
    final root = current;
    if (root != null && p.isWithin(root, path)) return;
    await _host.call('access_grant', {'projectId': projectId, 'path': path});
    _allowed.add(key);
  }

  final _mounted = <String>{};

  /// Records the mount again the next time: it may have been taken out since.
  void forgetMount(String projectId, String path) =>
      _mounted.remove('$projectId\u0000$path');

  /// Lets the project read a dataset by its path (read-only, never copied). The person chose the path in the app,
  /// which is what the host asks for, so the app records it with the host once.
  Future<void> mount(String projectId, String path) async {
    if (!_mounted.add('$projectId\u0000$path')) return;
    try {
      await _host.call('dataset_mount', {'projectId': projectId, 'path': path});
    } on Object {
      _mounted.remove('$projectId\u0000$path');
      rethrow;
    }
  }

  final _ids = <String, Future<String>>{};

  /// The folder of the project that holds [path]: the nearest one above it
  /// with a `projectspec.json`, else [path] itself when
  /// it is a folder, else its folder.
  static String rootOf(String path) {
    var folder = FileSystemEntity.isDirectorySync(path)
        ? Directory(path)
        : File(path).parent;
    final start = folder.path;
    for (var i = 0; i < 16; i++) {
      if (File(p.join(folder.path, 'projectspec.json')).existsSync()) {
        return folder.path;
      }
      final up = folder.parent;
      if (up.path == folder.path) break;
      folder = up;
    }
    return start;
  }

  /// The host's id for the project that holds [path].
  Future<String> idOf(String path) => _ids.putIfAbsent(rootOf(path), () async {
    final root = rootOf(path);
    try {
      final project = await _host.call('open_project', {
        'rootPath': root,
      }) as Map<String, dynamic>;
      return project['id'] as String;
    } on Object {
      _ids.remove(root);
      rethrow;
    }
  });
}

/// The folder holding the `service/`, `runtime/` and `uv/` the app carries (the host's `resources`), for the executable
/// at [executable]: `Contents/Resources` in a macOS bundle, `data/mlstudio` beside the executable elsewhere. Null when
/// the app was built without them (`ML_STUDIO_BUNDLE=0`), so a development run uses its own settings.
String? bundledResources(
  String executable, {
  bool? macOS,
  bool Function(String path)? exists,
}) {
  final has = exists ?? (path) => Directory(path).existsSync();
  final dir = (macOS ?? Platform.isMacOS)
      ? p.join(p.dirname(p.dirname(executable)), 'Resources')
      : p.join(p.dirname(executable), 'data', 'mlstudio');
  return has(p.join(dir, 'service')) ? dir : null;
}
