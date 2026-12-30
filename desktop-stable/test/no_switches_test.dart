import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every on-or-off choice in the app is a checkbox, never a switch.
void main() {
  test('the app has no switch widgets', () {
    final found = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      if (RegExp(r'\b(Switch|SwitchListTile|CupertinoSwitch)\s*\(')
          .hasMatch(text)) {
        found.add(file.path);
      }
    }
    expect(found, isEmpty, reason: 'use CheckRow: $found');
  });
}
