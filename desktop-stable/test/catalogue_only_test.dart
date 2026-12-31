import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app's controls all come from the component catalogue (lib/components and the shared widgets of the
/// playground folder): a plain Material control used directly would look and behave differently.
void main() {
  // Material controls that have a catalogue component, and where they are allowed (the catalogue itself).
  final banned = <String, List<String>>{
    r'ElevatedButton|OutlinedButton|TextButton|FilledButton|IconButton': [],
    r'PopupMenuButton|SegmentedButton|ToggleButtons|TabBar|ChoiceChip|FilterChip|ActionChip|InputChip':
        [],
    r'Checkbox|Radio|Switch|SwitchListTile|CheckboxListTile|RadioListTile': [],
    r'ListTile|ExpansionTile|Card|AlertDialog|SnackBar|Chip': [],
    // The menu row of the catalogue's own context menu is the one place an ink well is used.
    r'InkWell|InkResponse': ['lib/components/context_menu.dart'],
    // A drop-down is a field that opens the catalogue's menu.
    r'DropdownButton|DropdownButtonFormField|showMenu': [
      // Menus open through the catalogue's own menu, which is built on showMenu.
      'lib/components/context_menu.dart',
    ],
  };

  test('no plain Material control is used outside the catalogue', () {
    final found = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      for (final MapEntry(key: names, value: allowed) in banned.entries) {
        if (allowed.contains(file.path)) continue;
        // A whole word, not part of a longer name such as StatusChip or PanelCard.
        final hit = RegExp(
          '(^|[^A-Za-z0-9_])($names)\\s*[(<]',
          multiLine: true,
        ).firstMatch(text);
        if (hit != null) found.add('${file.path}: ${hit.group(2)}');
      }
    }
    expect(found, isEmpty, reason: 'use the catalogue component: $found');
  });
}
