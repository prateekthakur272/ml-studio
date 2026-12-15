import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
}
