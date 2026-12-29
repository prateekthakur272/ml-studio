import 'dart:io';

import 'package:path/path.dart' as p;

/// Where a project keeps its own Python environment: a small uv project in
/// `<project>/.mlstudio/python/` with its packages (`pyproject.toml`), their
/// exact versions (`uv.lock`), its uv settings (`uv.toml`) and the environment
/// (`.venv`). Nothing here is shared with another project.
class ProjectEnv {
  ProjectEnv._();

  static String folderOf(String projectRoot) =>
      p.join(projectRoot, '.mlstudio', 'python');

  /// The environment's Python, whether or not it exists yet.
  static String pythonOf(String projectRoot) => p.join(
    folderOf(projectRoot),
    '.venv',
    Platform.isWindows ? 'Scripts' : 'bin',
    Platform.isWindows ? 'python.exe' : 'python',
  );

  static bool exists(String projectRoot) =>
      File(pythonOf(projectRoot)).existsSync();

  static String settingsFileOf(String projectRoot) =>
      p.join(folderOf(projectRoot), 'uv.toml');
}

/// Where a project gets its packages from: PyPI unless it says otherwise. They
/// are lines of the project's own `uv.toml`, which is never rewritten beyond
/// these two settings.
class PackageSources {
  const PackageSources({this.indexUrl = '', this.extraIndexUrls = const []});

  final String indexUrl;
  final List<String> extraIndexUrls;

  bool get isDefault => indexUrl.isEmpty && extraIndexUrls.isEmpty;

  static final _index = RegExp(
    r'^\s*index-url\s*=\s*"([^"]*)"',
    multiLine: true,
  );
  static final _extra = RegExp(
    r'^\s*extra-index-url\s*=\s*\[([^\]]*)\]',
    multiLine: true,
  );

  static PackageSources read(String projectRoot) {
    try {
      final text = File(ProjectEnv.settingsFileOf(projectRoot))
          .readAsStringSync();
      return PackageSources(
        indexUrl: _index.firstMatch(text)?.group(1) ?? '',
        extraIndexUrls: [
          for (final m in RegExp(
            r'"([^"]+)"',
          ).allMatches(_extra.firstMatch(text)?.group(1) ?? ''))
            m.group(1)!,
        ],
      );
    } on Object {
      return const PackageSources();
    }
  }

  /// What is wrong with a package source address, or null. Only web
  /// addresses, so a setting cannot name a file or a command.
  static String? problemWith(String url) {
    final text = url.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !uri.hasAuthority ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                (uri.host == 'localhost' || uri.host == '127.0.0.1'))) ||
        RegExp(r'[\s"\\]').hasMatch(text)) {
      return 'Use an address starting with https:// (http:// only for localhost).';
    }
    return null;
  }

  /// Writes the two settings into the project's `uv.toml`, keeping everything
  /// else in it (comments, other settings) as it was.
  void write(String projectRoot) {
    final file = File(ProjectEnv.settingsFileOf(projectRoot));
    var lines = <String>[];
    try {
      lines = file.readAsLinesSync();
    } on Object {
      // No file yet.
    }
    final kept = <String>[];
    var skipping = false;
    for (final line in lines) {
      if (skipping) {
        if (line.contains(']')) skipping = false;
        continue;
      }
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('index-url') ||
          trimmed.startsWith('extra-index-url')) {
        // An array may continue on later lines.
        if (trimmed.contains('[') && !trimmed.contains(']')) skipping = true;
        continue;
      }
      kept.add(line);
    }
    while (kept.isNotEmpty && kept.last.trim().isEmpty) {
      kept.removeLast();
    }
    if (indexUrl.isNotEmpty) kept.add('index-url = "$indexUrl"');
    if (extraIndexUrls.isNotEmpty) {
      kept.add(
        'extra-index-url = [${extraIndexUrls.map((u) => '"$u"').join(', ')}]',
      );
    }
    file.parent.createSync(recursive: true);
    File('${file.path}.part')
      ..writeAsStringSync('${kept.join('\n')}\n')
      ..renameSync(file.path);
  }
}
