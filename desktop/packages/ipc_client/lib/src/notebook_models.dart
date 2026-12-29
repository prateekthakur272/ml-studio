/// What `NotebookService` sends (docs/architecture/notebooks.md).
library;

import 'playground_models.dart' show decodeJsonObject;

/// The state of a notebook's kernel.
class KernelState {
  const KernelState({
    required this.state,
    this.python = '',
    this.pythonVersion = '',
    this.problem = '',
    this.sandbox = '',
  });

  /// `none`, `starting`, `idle`, `busy` or `dead`.
  final String state;
  final String python;
  final String pythonVersion;

  /// Why the kernel is dead or did not start.
  final String problem;

  /// How the kernel is confined: `confined`, `confined, network allowed`, or
  /// `none: ...` on a system that cannot confine it. Empty when not known.
  final String sandbox;

  /// False when the kernel runs without any confinement.
  bool get confined => sandbox.startsWith('confined');

  bool get running => state == 'idle' || state == 'busy';
}

/// One thing a running cell reports. [data] maps a MIME type to its value.
class CellEvent {
  const CellEvent(this.type, this.json);

  factory CellEvent.parse(String text) {
    final m = decodeJsonObject(text);
    return CellEvent(m['type'] as String? ?? '', m);
  }

  /// `input`, `stream`, `display`, `result`, `error`, `clear`, `truncated`
  /// or `done`.
  final String type;
  final Map<String, Object?> json;

  String get streamName => json['name'] as String? ?? 'stdout';
  String get text => json['text'] as String? ?? '';
  int? get executionCount => (json['execution_count'] as num?)?.toInt();
  String? get displayId => json['display_id'] as String?;
  bool get isUpdate => json['update'] == true;
  bool get clearWaits => json['wait'] == true;

  Map<String, Object?> get data =>
      (json['data'] as Map?)?.cast<String, Object?>() ?? const {};

  String get errorName => json['ename'] as String? ?? '';
  String get errorValue => json['evalue'] as String? ?? '';
  List<String> get traceback => [
    for (final line in json['traceback'] as List? ?? const []) '$line',
  ];

  /// For `done`: `ok`, `error`, `aborted` or `dead`.
  String get status => json['status'] as String? ?? 'ok';
}
