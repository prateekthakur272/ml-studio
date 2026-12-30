import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'project_app_files.dart';

/// What a project lets its own code do, as chosen in this app. It is kept in the app's own folder by the project's
/// path (`sandbox.json`), not in the project, which holds nothing of the app's. Code of the project (a notebook's kernel,
/// a model file it loads) runs confined by it.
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
      ProjectAppFiles.file(projectRoot, 'sandbox.json').path;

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
