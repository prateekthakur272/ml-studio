import 'dart:async';

import '../core/log.dart';
import '../core/storage/preferences.dart';
import 'window_manager.dart';

/// Restores the window's last position and size at startup and saves it when
/// the user moves or resizes the window.
class WindowPersistence {
  WindowPersistence(
    this._window,
    this._preferences, [
    this._log,
    this._saveDelay = const Duration(milliseconds: 500),
  ]);

  final DesktopWindowController _window;
  final Preferences _preferences;
  final LogStore? _log;
  final Duration _saveDelay;
  Timer? _timer;

  Future<void> start() async {
    final saved = _preferences.state.window;
    if (saved != null) {
      final applied = await _window.setFrame(saved);
      _log?.record(
        applied ? 'info' : 'warning',
        'window',
        applied ? 'WINDOW_RESTORED' : 'WINDOW_RESTORE_SKIPPED',
        applied
            ? 'restored the saved window frame'
            : 'the saved window frame is not on any screen',
      );
    }
    _window.listenForFrameChanges(_onChanged);
  }

  void _onChanged(WindowFrame frame) {
    _timer?.cancel();
    _timer = Timer(_saveDelay, () {
      _preferences.updateState((s) => s.copyWith(window: frame));
    });
  }

  void dispose() => _timer?.cancel();
}
