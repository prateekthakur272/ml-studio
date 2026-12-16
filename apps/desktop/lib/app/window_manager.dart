import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/storage/preferences.dart';

/// Bridges single-window macOS chrome actions (drag, zoom, title) to `NSWindow`.
class DesktopWindowController {
  const DesktopWindowController({bool? nativeChrome})
    : _chromeOverride = nativeChrome;

  final bool? _chromeOverride;
  static const _channel = MethodChannel('ml_studio/window');

  bool get _enabled => _chromeOverride ?? (!kIsWeb && Platform.isMacOS);

  Future<void> setTitle(String title) async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<void>('setWindowTitle', {'title': title});
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }

  Future<void> startDrag() async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }

  Future<void> toggleZoom() async {
    if (!_enabled) return;
    try {
      await _channel.invokeMethod<void>('toggleZoom');
    } on MissingPluginException {
      // Ignore in widget tests.
    }
  }

  /// Current window frame in the platform's coordinates, or null if unknown.
  Future<WindowFrame?> getFrame() async {
    if (!_enabled) return null;
    try {
      return WindowFrame.fromJson(
        await _channel.invokeMethod<Object>('getWindowFrame'),
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Moves and resizes the window. The platform refuses a frame that would be
  /// off every screen; returns whether it was applied.
  Future<bool> setFrame(WindowFrame frame) async {
    if (!_enabled) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'setWindowFrame',
            frame.toJson(),
          ) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Calls [onChanged] whenever the user moves or resizes the window.
  void listenForFrameChanges(void Function(WindowFrame frame) onChanged) {
    if (!_enabled) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'frameChanged') return;
      final frame = WindowFrame.fromJson(call.arguments);
      if (frame != null) onChanged(frame);
    });
  }
}
