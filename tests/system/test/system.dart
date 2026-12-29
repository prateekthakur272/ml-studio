import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

/// The built binder, which finds the runtime beside it.
WorkerConfig systemRuntime() =>
    WorkerConfig.discover(searchFrom: [Directory.current.path])!;

/// The runtime's own test data: these tests check the product as a whole.
String fixture(String relative) => p.join(
  // binder/build/mlstudio-binder sits two folders below the repository root.
  p.dirname(p.dirname(p.dirname(systemRuntime().binder))),
  'runtime',
  'fixtures',
  relative,
);

Future<String>? _project;

/// A project with its own Python environment, made once for all the tests
/// (uv's cache makes it quick after the first time). The services run on it.
Future<String> systemProject() => _project ??= _makeProject();

Future<String> _makeProject() async {
  final root = p.join(Directory.systemTemp.path, 'mlstudio-system-project');
  final python = p.join(
    root,
    '.mlstudio',
    'python',
    '.venv',
    Platform.isWindows ? 'Scripts' : 'bin',
    Platform.isWindows ? 'python.exe' : 'python',
  );
  if (File(python).existsSync()) return root;
  Directory(root).createSync(recursive: true);
  await _envTask('project_env.sync', {
    'project': root,
    // Training and conversion tests need PyTorch in the project.
    'packages': ['torch', 'torchvision', 'onnx'],
  });
  return root;
}

/// Adds a package to the shared project (the project's own uv does the work).
Future<void> addToSystemProject(String requirement) async =>
    _envTask('project_env.add', {
      'project': await systemProject(),
      'requirements': [requirement],
    });

Future<void> _envTask(String type, Map<String, Object?> config) async {
  final worker = WorkerManager(systemRuntime());
  try {
    await worker.start();
    final client = worker.client!;
    final id = 'system-$type';
    await client.startTask(id, type, {
      ...config,
      'python_dir': p.join(
        Directory.systemTemp.path,
        'mlstudio-system-pythons',
      ),
    });
    await for (final update in client.taskEvents(id)) {
      if (update.status == TaskStatus.failed) {
        throw StateError('$type failed: ${update.error}');
      }
      if (update.status == TaskStatus.completed) break;
    }
  } finally {
    await worker.dispose();
  }
}
