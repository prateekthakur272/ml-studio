/// A package in a project's environment.
class InstalledPackage {
  const InstalledPackage(
    this.name,
    this.version, {
    required this.direct,
    this.locked = false,
  });

  factory InstalledPackage.fromJson(Map<String, Object?> j) => InstalledPackage(
    '${j['name']}',
    '${j['version']}',
    direct: j['direct'] == true,
    locked: j['locked'] == true,
  );

  final String name;
  final String version;

  /// The project asked for it. Others are there because a package needs them,
  /// and go when nothing does.
  final bool direct;

  /// A library of ML Studio's own runtime, which runs on this environment: it
  /// stays, and cannot be removed here.
  final bool locked;
}

/// A package a search found.
class FoundPackage {
  const FoundPackage({
    required this.name,
    required this.summary,
    this.version = '',
    this.requiresPython = '',
    this.fromPyPI = false,
  });

  factory FoundPackage.fromJson(Map<String, Object?> j) => FoundPackage(
    name: '${j['name']}',
    summary: '${j['summary'] ?? ''}',
    version: '${j['version'] ?? ''}',
    requiresPython: '${j['requires_python'] ?? ''}',
    fromPyPI: j['source'] == 'pypi',
  );

  final String name;
  final String summary;

  /// The latest version, when PyPI answered; empty for a suggestion.
  final String version;
  final String requiresPython;
  final bool fromPyPI;
}

/// The same name however it is spelled (PEP 503).
String normalisedName(String name) =>
    name.replaceAll(RegExp(r'[-_.]+'), '-').toLowerCase();

/// Whether [text] reads as a package name with an optional version, such as
/// `pandas` or `numpy>=1.26,<3`: the only things that can be added.
bool isRequirement(String text) => _requirement.hasMatch(text.trim());

final _requirement = RegExp(
  r'^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?'
  r'(?:\[[A-Za-z0-9._, -]+\])?\s*'
  r'(?:(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9][A-Za-z0-9.*+!_-]*'
  r'(?:\s*,\s*(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9][A-Za-z0-9.*+!_-]*)*)?$',
);

/// The package a requirement is about, as a normalised name.
String requirementName(String requirement) =>
    normalisedName(requirement.trim().split(RegExp(r'[\[<>=!~\s]')).first);
