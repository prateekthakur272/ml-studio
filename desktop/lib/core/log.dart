import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Severity level extracted from structured or plain log lines.
enum LogSeverity { info, warning, error }

/// Parsed view of a single line stored in [LogStore].
class ParsedLogLine {
  const ParsedLogLine({
    required this.timestamp,
    required this.level,
    required this.source,
    required this.code,
    required this.message,
    required this.plainLine,
  });

  final DateTime? timestamp;
  final LogSeverity level;
  final String source;
  final String? code;
  final String message;
  final String plainLine;

  String get searchable => '$source ${code ?? ''} $message'.toLowerCase();

  String get timeText {
    final t = timestamp?.toLocal();
    if (t == null) return '--:--:--';
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final ss = t.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  static LogSeverity _parseLevel(String? raw) => switch (raw?.toLowerCase()) {
    'error' || 'err' || 'critical' || 'fatal' => LogSeverity.error,
    'warning' || 'warn' => LogSeverity.warning,
    _ => LogSeverity.info,
  };

  /// Parses JSON log envelopes or falls back to plain-text heuristics.
  static ParsedLogLine parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final ts = DateTime.tryParse(decoded['timestamp'] as String? ?? '');
          final level = _parseLevel(
            (decoded['severity'] ?? decoded['level']) as String?,
          );
          final source =
              (decoded['component'] ?? decoded['logger'] ?? 'app') as String;
          final code = decoded['code'] as String?;
          final msg = (decoded['message'] ?? decoded['event'] ?? trimmed)
              .toString();
          return ParsedLogLine(
            timestamp: ts,
            level: level,
            source: source,
            code: code,
            message: msg,
            plainLine: raw,
          );
        }
      } catch (_) {}
    }
    final lower = trimmed.toLowerCase();
    final level = lower.contains('error') || lower.contains('traceback')
        ? LogSeverity.error
        : (lower.contains('warn') ? LogSeverity.warning : LogSeverity.info);
    return ParsedLogLine(
      timestamp: null,
      level: level,
      source: 'worker',
      code: null,
      message: trimmed,
      plainLine: raw,
    );
  }
}

/// Keeps recent lines for the UI and writes them to rotating local files.
class LogStore extends ChangeNotifier {
  LogStore({this.directory, this.maxBytes = 1 << 20, this.keptFiles = 3});

  /// Null disables file output (tests).
  final Directory? directory;
  final int maxBytes;
  final int keptFiles;
  static const _maxLines = 500;

  final _lines = ListQueue<String>();
  Iterable<String> get lines => _lines;

  void record(
    String severity,
    String component,
    String code,
    String message, {
    String? taskId,
  }) => add(
    jsonEncode({
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'severity': severity,
      'component': component,
      'task_id': taskId,
      'code': code,
      'message': message,
    }),
  );

  /// Adds an already formatted line, such as worker output.
  void add(String line) {
    _lines.addLast(line);
    if (_lines.length > _maxLines) _lines.removeFirst();
    _write(line);
    notifyListeners();
  }

  /// Clears in-memory log lines shown in the UI without touching disk files.
  void clear() {
    if (_lines.isEmpty) return;
    _lines.clear();
    notifyListeners();
  }

  void _write(String line) {
    final directory = this.directory;
    if (directory == null) return;
    try {
      directory.createSync(recursive: true);
      final file = File(p.join(directory.path, 'app.log'));
      if (file.existsSync() && file.lengthSync() > maxBytes) _rotate(file);
      file.writeAsStringSync('$line\n', mode: FileMode.append);
    } on FileSystemException catch (error) {
      // Logging must not take the application down.
      debugPrint('log write failed: $error');
    }
  }

  void _rotate(File current) {
    for (var i = keptFiles - 1; i >= 1; i--) {
      final older = File('${current.path}.$i');
      if (older.existsSync()) older.renameSync('${current.path}.${i + 1}');
    }
    current.renameSync('${current.path}.1');
  }
}
