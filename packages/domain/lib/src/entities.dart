/// A project: a name and a directory chosen by the user.
class Project {
  const Project({
    required this.id,
    required this.name,
    required this.rootPath,
    required this.createdAt,
    required this.updatedAt,
    required this.schemaVersion,
  });

  final String id;
  final String name;
  final String rootPath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schemaVersion;
}

/// A registered model file.
class Artifact {
  const Artifact({
    required this.id,
    required this.projectId,
    required this.displayName,
    required this.uri,
    required this.format,
    required this.artifactKind,
    required this.sizeBytes,
    required this.createdAt,
    required this.availabilityStatus,
    this.checksum,
  });

  final String id;
  final String projectId;
  final String displayName;
  final String uri;
  final String format;
  final String artifactKind;
  final int sizeBytes;
  final String? checksum;
  final DateTime createdAt;
  final String availabilityStatus;
}

/// Model metadata detected when an artifact was imported.
class ModelRecord {
  const ModelRecord({
    required this.id,
    required this.projectId,
    required this.artifactId,
    required this.name,
    required this.supportLevel,
    required this.createdAt,
    this.framework,
    this.frameworkVersion,
    this.warnings = const [],
    this.nodeCount = 0,
  });

  final String id;
  final String projectId;
  final String artifactId;
  final String name;
  final String? framework;
  final String? frameworkVersion;
  final String supportLevel;
  final List<String> warnings;
  final int nodeCount;
  final DateTime createdAt;
}
