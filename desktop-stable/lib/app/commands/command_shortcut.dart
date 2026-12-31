import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A keyboard shortcut written once; ⌘ on macOS and Ctrl elsewhere.
@immutable
class CommandShortcut {
  const CommandShortcut(
    this.key, {
    this.primary = true,
    this.shift = false,
    this.alt = false,
  });

  final LogicalKeyboardKey key;

  /// ⌘ on macOS, Ctrl on Windows and Linux.
  final bool primary;
  final bool shift;
  final bool alt;

  SingleActivator activator({required bool isMac}) => SingleActivator(
    key,
    meta: primary && isMac,
    control: primary && !isMac,
    shift: shift,
    alt: alt,
  );

  /// `⇧⌘K` on macOS, `Ctrl+Shift+K` elsewhere.
  String label({required bool isMac}) {
    final name = _keyName(key);
    if (isMac) {
      return '${alt ? '⌥' : ''}${shift ? '⇧' : ''}${primary ? '⌘' : ''}$name';
    }
    return [
      if (primary) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      name,
    ].join('+');
  }

  static String _keyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.comma) return ',';
    if (key == LogicalKeyboardKey.backquote) return '`';
    if (key == LogicalKeyboardKey.period) return '.';
    if (key == LogicalKeyboardKey.arrowLeft) return '←';
    if (key == LogicalKeyboardKey.arrowRight) return '→';
    return key.keyLabel.toUpperCase();
  }
}
