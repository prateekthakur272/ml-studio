import 'dart:convert';
import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:path/path.dart' as p;

/// What a person prefers for a project, as `projectspec.json` holds it: `description`, `python.version` and `preferences`.
/// The project file is the project's, so it is read here and written by the host (which keeps what the project asks
/// for, `sandbox` and `python.interpreter`, as it is).
class ProjectConfigData {
  const ProjectConfigData({
    required this.description,
    required this.defaultFormat,
    this.pythonVersion,
    this.copyExternalData = false,
    required this.showWarnings,
    required this.autoFitOnOpen,
    required this.hasArtifactsDir,
  });

  final String description;
  final String defaultFormat;

  /// The Python the project's environment is made with, like `3.12`; null is the app's default.
  final String? pythonVersion;
  final bool copyExternalData;
  final bool showWarnings;
  final bool autoFitOnOpen;
  final bool hasArtifactsDir;

  static const defaults = ProjectConfigData(
    description: '',
    defaultFormat: 'onnx',
    copyExternalData: false,
    showWarnings: true,
    autoFitOnOpen: true,
    hasArtifactsDir: false,
  );
}

/// Writes the preferences into the project's file: the host does it (`project_preferences_set`).
typedef PreferencesWriter = Future<void> Function(
  String projectId,
  Map<String, Object?> preferences,
);

/// A project's folder, as the app sees it. The folder holds the project (`projectspec.json`, `artifacts/`, `workflows/`,
/// `notebooks/`) and nothing of the app's own.
class ProjectFolder {
  ProjectFolder._();

  static const specFileName = 'projectspec.json';
  static const artifactsDirName = 'artifacts';

  /// Set once at start (and by tests): how preferences are written into the project's file.
  static PreferencesWriter? writer;

  static String specPath(String rootPath) => p.join(rootPath, specFileName);

  static String artifactsPath(String rootPath) =>
      p.join(rootPath, artifactsDirName);

  /// Whether [rootPath] is a project: it has a project file.
  static bool isProject(String rootPath) =>
      File(specPath(rootPath)).existsSync();

  /// The preferences in the project's file (the defaults for what it does not say, or when it cannot be read).
  static ProjectConfigData readSync(String rootPath) {
    const d = ProjectConfigData.defaults;
    final hasArtifacts = Directory(artifactsPath(rootPath)).existsSync();
    Object? doc;
    try {
      doc = jsonDecode(File(specPath(rootPath)).readAsStringSync());
    } on Object {
      doc = null;
    }
    if (doc is! Map) {
      return ProjectConfigData(
        description: d.description,
        defaultFormat: d.defaultFormat,
        showWarnings: d.showWarnings,
        autoFitOnOpen: d.autoFitOnOpen,
        hasArtifactsDir: hasArtifacts,
      );
    }
    final prefs = doc['preferences'] is Map
        ? doc['preferences'] as Map
        : const {};
    final python = doc['python'] is Map ? doc['python'] as Map : const {};
    String text(Object? v, String fallback) => v is String ? v : fallback;
    bool flag(Object? v, bool fallback) => v is bool ? v : fallback;
    return ProjectConfigData(
      description: text(doc['description'], d.description),
      defaultFormat: text(prefs['default_format'], d.defaultFormat),
      pythonVersion: python['version'] is String
          ? python['version'] as String
          : null,
      copyExternalData: flag(prefs['copy_external_data'], d.copyExternalData),
      showWarnings: flag(prefs['show_warnings'], d.showWarnings),
      autoFitOnOpen: flag(prefs['auto_fit_on_open'], d.autoFitOnOpen),
      hasArtifactsDir: hasArtifacts,
    );
  }

  /// Writes the preferences into the project's `projectspec.json`.
  static Future<void> saveSettings(
    Project project, {
    required String description,
    required String defaultFormat,
    String? pythonVersion,
    bool? copyExternalData,
    required bool showWarnings,
    required bool autoFitOnOpen,
  }) async {
    final write = writer;
    if (write == null) {
      throw StateError(
        'The host is not connected: preferences cannot be saved.',
      );
    }
    final current = readSync(project.rootPath);
    await write(project.id, {
      'description': description.trim(),
      'pythonVersion': pythonVersion ?? current.pythonVersion,
      'defaultFormat': defaultFormat,
      'showWarnings': showWarnings,
      'autoFitOnOpen': autoFitOnOpen,
      'copyExternalData': copyExternalData ?? current.copyExternalData,
    });
  }
}
