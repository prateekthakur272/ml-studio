import 'dart:convert';
import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

/// Disk layout, config files, and properties stored inside a project folder.
class ProjectConfigData {
  const ProjectConfigData({
    required this.description,
    required this.defaultFormat,
    required this.defaultImportMode,
    this.copyExternalData = false,
    required this.showWarnings,
    required this.autoFitOnOpen,
    required this.hasProjectManifest,
    required this.hasConfigFile,
    required this.hasArtifactsDir,
  });

  final String description;
  final String defaultFormat;
  final String defaultImportMode;
  final bool copyExternalData;
  final bool showWarnings;
  final bool autoFitOnOpen;
  final bool hasProjectManifest;
  final bool hasConfigFile;
  final bool hasArtifactsDir;

  static const defaults = ProjectConfigData(
    description: '',
    defaultFormat: 'onnx',
    defaultImportMode: 'link',
    copyExternalData: false,
    showWarnings: true,
    autoFitOnOpen: true,
    hasProjectManifest: false,
    hasConfigFile: false,
    hasArtifactsDir: false,
  );
}

class ProjectFolder {
  ProjectFolder._();

  static const configDirName = '.mlstudio';
  static const manifestFileName = 'project.json';
  static const configFileName = 'config.json';
  static const artifactsDirName = 'artifacts';

  static String configDirPath(String rootPath) =>
      p.join(rootPath, configDirName);

  static String manifestPath(String rootPath) =>
      p.join(rootPath, configDirName, manifestFileName);

  static String configPath(String rootPath) =>
      p.join(rootPath, configDirName, configFileName);

  static String artifactsPath(String rootPath) =>
      p.join(rootPath, artifactsDirName);

  static const _encoder = JsonEncoder.withIndent('  ');

  /// Creates the project directory structure, manifest, and default config.
  static Future<void> scaffold(Project project) async {
    final rootDir = Directory(project.rootPath);
    if (!await rootDir.exists()) {
      await rootDir.create();
    }
    await Directory(configDirPath(project.rootPath)).create(recursive: true);
    await Directory(artifactsPath(project.rootPath)).create(recursive: true);

    final manifest = <String, Object?>{
      'id': project.id,
      'name': project.name,
      'schemaVersion': project.schemaVersion,
      'createdAt': project.createdAt.toUtc().toIso8601String(),
      'updatedAt': project.updatedAt.toUtc().toIso8601String(),
      'paths': {'artifacts': artifactsDirName},
      'properties': {'description': '', 'defaultFormat': 'onnx'},
    };
    final config = <String, Object?>{
      'schemaVersion': 1,
      'import': {'defaultMode': 'link', 'copyExternalData': false},
      'viewer': {'showWarnings': true, 'autoFitOnOpen': true},
    };

    await File(manifestPath(project.rootPath))
        .writeAsString('${_encoder.convert(manifest)}\n');
    await File(configPath(project.rootPath))
        .writeAsString('${_encoder.convert(config)}\n');
  }

  /// Writes a new project name into the manifest, leaving the rest as it is.
  /// Does nothing if there is no readable manifest.
  static Future<void> rename(
    String rootPath,
    String name,
    DateTime Function() clock,
  ) async {
    final file = File(manifestPath(rootPath));
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return;
      decoded['name'] = name;
      decoded['updatedAt'] = clock().toUtc().toIso8601String();
      final part = File('${file.path}.part');
      await part.writeAsString('${_encoder.convert(decoded)}\n');
      await part.rename(file.path);
    } on FormatException {
      // Edited by hand into something unreadable: leave it.
    } on FileSystemException {
      // Read-only or gone: the app's own record still has the name.
    }
  }

  /// Reads the project folder status, manifest properties, and config.
  static ProjectConfigData readSync(String rootPath) {
    final manifestFile = File(manifestPath(rootPath));
    final configFile = File(configPath(rootPath));
    final artifactsDir = Directory(artifactsPath(rootPath));

    final hasManifest = manifestFile.existsSync();
    final hasConfig = configFile.existsSync();
    final hasArtifacts = artifactsDir.existsSync();

    var description = '';
    var defaultFormat = 'onnx';
    var defaultImportMode = 'link';
    var copyExternalData = false;
    var showWarnings = true;
    var autoFitOnOpen = true;

    if (hasManifest) {
      try {
        final decoded = jsonDecode(manifestFile.readAsStringSync());
        if (decoded is Map<String, Object?>) {
          final props = decoded['properties'];
          if (props is Map<String, Object?>) {
            if (props['description'] case final String d) description = d;
            if (props['defaultFormat'] case final String f) defaultFormat = f;
          }
        }
      } on FormatException {
        // Ignore malformed user edits; keep safe defaults.
      } on IOException {
        // Ignore transient read issues.
      }
    }

    if (hasConfig) {
      try {
        final decoded = jsonDecode(configFile.readAsStringSync());
        if (decoded is Map<String, Object?>) {
          final imp = decoded['import'];
          if (imp is Map<String, Object?>) {
            if (imp['defaultMode'] case final String m) {
              defaultImportMode = m;
            }
            if (imp['copyExternalData'] case final bool c) {
              copyExternalData = c;
            }
          }
          final viewer = decoded['viewer'];
          if (viewer is Map<String, Object?>) {
            if (viewer['showWarnings'] case final bool w) showWarnings = w;
            if (viewer['autoFitOnOpen'] case final bool a) autoFitOnOpen = a;
          }
        }
      } on FormatException {
        // Ignore malformed user edits; keep safe defaults.
      } on IOException {
        // Ignore transient read issues.
      }
    }

    return ProjectConfigData(
      description: description,
      defaultFormat: defaultFormat,
      defaultImportMode: defaultImportMode,
      copyExternalData: copyExternalData,
      showWarnings: showWarnings,
      autoFitOnOpen: autoFitOnOpen,
      hasProjectManifest: hasManifest,
      hasConfigFile: hasConfig,
      hasArtifactsDir: hasArtifacts,
    );
  }

  /// Persists updated properties and config to `.mlstudio/project.json` and `config.json`.
  static Future<void> saveSettings(
    Project project, {
    required String description,
    required String defaultFormat,
    required String defaultImportMode,
    bool? copyExternalData,
    required bool showWarnings,
    required bool autoFitOnOpen,
  }) async {
    await Directory(configDirPath(project.rootPath)).create(recursive: true);

    final manifestFile = File(manifestPath(project.rootPath));
    Map<String, Object?> manifest = {
      'id': project.id,
      'name': project.name,
      'schemaVersion': project.schemaVersion,
      'createdAt': project.createdAt.toUtc().toIso8601String(),
      'paths': {'artifacts': artifactsDirName},
    };
    if (await manifestFile.exists()) {
      try {
        final existing = jsonDecode(await manifestFile.readAsString());
        if (existing is Map<String, Object?>) manifest = Map.of(existing);
      } on FormatException {
        // Replace malformed manifest cleanly.
      }
    }
    manifest['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    final existingProps = manifest['properties'];
    final props = existingProps is Map<String, Object?>
        ? Map<String, Object?>.of(existingProps)
        : <String, Object?>{};
    props['description'] = description.trim();
    props['defaultFormat'] = defaultFormat;
    manifest['properties'] = props;
    await manifestFile.writeAsString('${_encoder.convert(manifest)}\n');

    final configFile = File(configPath(project.rootPath));
    Map<String, Object?> config = {'schemaVersion': 1};
    if (await configFile.exists()) {
      try {
        final existing = jsonDecode(await configFile.readAsString());
        if (existing is Map<String, Object?>) config = Map.of(existing);
      } on FormatException {
        // Replace malformed config cleanly.
      }
    }
    final existingImport = config['import'];
    final imp = existingImport is Map<String, Object?>
        ? Map<String, Object?>.of(existingImport)
        : <String, Object?>{};
    imp['defaultMode'] = defaultImportMode;
    if (copyExternalData != null) {
      imp['copyExternalData'] = copyExternalData;
    }
    config['import'] = imp;

    final existingViewer = config['viewer'];
    final viewer = existingViewer is Map<String, Object?>
        ? Map<String, Object?>.of(existingViewer)
        : <String, Object?>{};
    viewer['showWarnings'] = showWarnings;
    viewer['autoFitOnOpen'] = autoFitOnOpen;
    config['viewer'] = viewer;

    await configFile.writeAsString('${_encoder.convert(config)}\n');
  }
}
