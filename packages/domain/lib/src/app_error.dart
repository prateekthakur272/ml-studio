/// Error categories from section 14 of the specification.
enum ErrorCode {
  invalidRequest('INVALID_REQUEST'),
  unsupportedFormat('UNSUPPORTED_FORMAT'),
  unsupportedOperator('UNSUPPORTED_OPERATOR'),
  artifactCorrupt('ARTIFACT_CORRUPT'),
  artifactNotFound('ARTIFACT_NOT_FOUND'),
  unsafeFormatRequiresConsent('UNSAFE_FORMAT_REQUIRES_CONSENT'),
  dependencyMissing('DEPENDENCY_MISSING'),
  frameworkUnavailable('FRAMEWORK_UNAVAILABLE'),
  deviceUnavailable('DEVICE_UNAVAILABLE'),
  resourceExhausted('RESOURCE_EXHAUSTED'),
  workerDisconnected('WORKER_DISCONNECTED'),
  taskCancelled('TASK_CANCELLED'),
  internalError('INTERNAL_ERROR');

  const ErrorCode(this.wireName);
  final String wireName;
}

/// Common structured error envelope.
class AppError implements Exception {
  AppError(
    this.code,
    this.message, {
    required this.component,
    this.details,
    this.taskId,
    this.recoverable = false,
  }) : diagnosticId = _nextDiagnosticId();

  final ErrorCode code;

  /// User-facing summary. Never a stack trace.
  final String message;
  final String component;

  /// Safe diagnostic context: no secrets, no tensor contents.
  final String? details;
  final String? taskId;
  final bool recoverable;

  /// Shown to the user and written to the log so the two can be matched.
  final String diagnosticId;

  static int _counter = 0;
  static String _nextDiagnosticId() {
    final time = DateTime.now().toUtc().millisecondsSinceEpoch.toRadixString(
      36,
    );
    return '$time-${(_counter++).toRadixString(36)}';
  }

  Map<String, Object?> toJson() => {
    'code': code.wireName,
    'message': message,
    'component': component,
    'details': details,
    'task_id': taskId,
    'recoverable': recoverable,
    'diagnostic_id': diagnosticId,
  };

  @override
  String toString() => '${code.wireName}: $message';
}
