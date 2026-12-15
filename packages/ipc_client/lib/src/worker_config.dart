import 'dart:io';

import 'package:path/path.dart' as p;

/// Where the Python worker lives and which interpreter runs it.
class WorkerConfig {
  const WorkerConfig({
    required this.pythonExecutable,
    required this.runtimeDirectory,
  });

  final String pythonExecutable;
  final String runtimeDirectory;

  String get entryPoint => p.join(runtimeDirectory, 'run_worker.py');

  /// Looks for `ML_STUDIO_RUNTIME_DIR` / `ML_STUDIO_PYTHON`, then walks up
  /// from [searchFrom] for a `runtime/` directory with its own virtualenv.
  /// Returns null if nothing usable is found. Never installs anything.
  static WorkerConfig? discover({
    required Iterable<String> searchFrom,
    Map<String, String>? environment,
  }) {
    final env = environment ?? Platform.environment;
    final candidates = <String>[?env['ML_STUDIO_RUNTIME_DIR']];
    for (final start in searchFrom) {
      var directory = p.absolute(start);
      while (true) {
        candidates.add(p.join(directory, 'runtime'));
        final parent = p.dirname(directory);
        if (parent == directory) break;
        directory = parent;
      }
    }
    for (final runtime in candidates) {
      if (!File(p.join(runtime, 'run_worker.py')).existsSync()) continue;
      final python =
          env['ML_STUDIO_PYTHON'] ??
          p.join(
            runtime,
            '.venv',
            Platform.isWindows ? r'Scripts\python.exe' : 'bin/python',
          );
      if (File(python).existsSync()) {
        return WorkerConfig(
          pythonExecutable: python,
          runtimeDirectory: runtime,
        );
      }
    }
    return null;
  }
}
