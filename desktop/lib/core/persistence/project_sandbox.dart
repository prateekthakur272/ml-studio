import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// What a project lets its own code do. It is the project's, kept in
/// `<project>/.mlstudio/sandbox.json`, so it goes with the project and no
/// setting of the app changes it. Code of the project (a notebook's kernel,
/// a model file it loads) runs confined by it (docs/architecture/sandbox.md).
///
/// The project's folder is always the one place such code may change. This
/// holds what it may do besides.
class ProjectSandbox {
  const ProjectSandbox({this.network = false, this.readable = const []});

  /// The code may use the network (to download data, say). Off unless the
  /// project turns it on.
  final bool network;

  /// More folders it may read, besides the project's own and its Python's:
  /// datasets and models kept elsewhere are added for it automatically.
  final List<String> readable;

  static const closed = ProjectSandbox();

  ProjectSandbox copyWith({bool? network, List<String>? readable}) =>
      ProjectSandbox(
        network: network ?? this.network,
        readable: readable ?? this.readable,
      );

  Map<String, Object?> toJson() => {
    'version': 1,
    'network': network,
    'readable': readable,
  };

  factory ProjectSandbox.fromJson(Object? json) {
    if (json is! Map) return closed;
    final folders = json['readable'];
    return ProjectSandbox(
      // Anything but a plain true keeps the network closed.
      network: json['network'] == true,
      readable: [
        if (folders is List)
          for (final f in folders)
            if (f is String && p.isAbsolute(f)) f,
      ],
    );
  }

  static String fileOf(String projectRoot) =>
      p.join(projectRoot, '.mlstudio', 'sandbox.json');

  /// A missing or broken file is the closed policy: the safe one.
  static ProjectSandbox read(String projectRoot) {
    try {
      return ProjectSandbox.fromJson(
        jsonDecode(File(fileOf(projectRoot)).readAsStringSync()),
      );
    } on Object {
      return closed;
    }
  }

  void write(String projectRoot) {
    final file = File(fileOf(projectRoot))..parent.createSync(recursive: true);
    File('${file.path}.part')
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()))
      ..renameSync(file.path);
  }
}
