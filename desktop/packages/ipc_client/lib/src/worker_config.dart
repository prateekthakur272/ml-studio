import 'dart:io';

import 'package:path/path.dart' as p;

/// Where the binder is. It is the only thing the app starts or knows: the
/// binder finds the runtime and starts its services.
class WorkerConfig {
  const WorkerConfig({required this.binder});

  final String binder;

  static String get binderName =>
      Platform.isWindows ? 'mlstudio-binder.exe' : 'mlstudio-binder';

  /// Looks, in order, at `ML_STUDIO_BINDER`; beside [executableDirectory] (a
  /// packaged app, including a macOS bundle's `Helpers`); and, walking up from
  /// [searchFrom], for a developer build in `binder/build/`. Returns null if
  /// there is none. Release builds pass no [searchFrom], so nothing planted in
  /// a parent folder is ever run.
  static WorkerConfig? discover({
    required Iterable<String> searchFrom,
    String? executableDirectory,
    Map<String, String>? environment,
  }) {
    final env = environment ?? Platform.environment;
    final candidates = <String>[
      ?env['ML_STUDIO_BINDER'],
      if (executableDirectory != null) ...[
        p.join(executableDirectory, binderName),
        p.join(p.dirname(executableDirectory), 'Helpers', binderName),
      ],
    ];
    for (final start in searchFrom) {
      var directory = p.absolute(start);
      while (true) {
        candidates.add(p.join(directory, 'binder', 'build', binderName));
        final parent = p.dirname(directory);
        if (parent == directory) break;
        directory = parent;
      }
    }
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return WorkerConfig(binder: candidate);
    }
    return null;
  }
}
