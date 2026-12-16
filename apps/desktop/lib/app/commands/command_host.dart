import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_command.dart';

/// Connects commands to the code that runs them.
///
/// The app registers the commands that work everywhere; the start screen and
/// the workspace register their own while they are on screen. A command with
/// no handler is disabled in menus and left out of the palette, so nothing
/// that cannot work is offered.
class CommandHost extends ChangeNotifier {
  final _handlers = <String, VoidCallback>{};
  bool _notifyScheduled = false;
  bool paletteOpen = false;

  bool isEnabled(String id) => _handlers.containsKey(id);

  /// Runs [id] if it is enabled. Returns whether it ran.
  bool run(String id) {
    final handler = _handlers[id];
    if (handler == null) return false;
    handler();
    return true;
  }

  /// Registers [handler] for [id] and returns a function that removes it
  /// again (only if it is still the registered one).
  VoidCallback register(String id, VoidCallback handler) {
    assert(kCommandsById.containsKey(id), 'Unknown command id: $id');
    _handlers[id] = handler;
    _scheduleNotify();
    return () {
      if (identical(_handlers[id], handler)) {
        _handlers.remove(id);
        _scheduleNotify();
      }
    };
  }

  /// Registers several at once; the result removes all of them.
  VoidCallback registerAll(Map<String, VoidCallback> handlers) {
    final removers = [
      for (final entry in handlers.entries) register(entry.key, entry.value),
    ];
    return () {
      for (final remove in removers) {
        remove();
      }
    };
  }

  /// Registration happens while widgets are initialising, mid-build, and menus
  /// listen to this host. Notifying then would rebuild a widget that is
  /// already building. A microtask can never run in the middle of a build, so
  /// listeners always hear about changes afterwards, whatever the frame phase.
  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      notifyListeners();
    });
  }
}
