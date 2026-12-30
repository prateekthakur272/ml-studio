import 'dart:async';

import 'package:flutter/foundation.dart';

/// What the host is doing to projects' Python environments (making one, adding or removing packages), kept from its
/// `env://progress` and `env://finished` events so the status bar can show it, whichever screen started it.
class EnvActivity extends ChangeNotifier {
  EnvActivity(Stream<({String name, Object? payload})> events) {
    _sub = events.listen(_on);
  }

  /// Shows nothing, for tests and previews.
  EnvActivity.none();

  StreamSubscription<({String name, Object? payload})>? _sub;
  final Map<String, String> _lines = {};

  /// The last thing said about [projectId]'s environment while it is being changed, or null when nothing is going on.
  String? lineOf(String projectId) => _lines[projectId];

  bool isBusy(String projectId) => _lines.containsKey(projectId);

  void _on(({String name, Object? payload}) event) {
    final payload = event.payload;
    if (payload is! Map) return;
    final id = payload['projectId'];
    if (id is! String) return;
    if (event.name == 'env://progress') {
      final line = '${payload['line']}'.trim();
      _lines[id] = line.isEmpty ? (_lines[id] ?? '') : line;
      notifyListeners();
    } else if (event.name == 'env://finished') {
      if (_lines.remove(id) != null) notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
