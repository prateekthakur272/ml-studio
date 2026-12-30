import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:ml_studio_desktop/core/log.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late LogStore log;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('mls-prefs');
    log = LogStore();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String read(String name) => File(p.join(dir.path, name)).readAsStringSync();

  test('a fresh install gets the defaults', () {
    final prefs = Preferences(PreferencesStore(dir, log));
    expect(prefs.settings, const AppSettings());
    expect(prefs.settings.checkForUpdatesOnLaunch, isTrue);
    expect(prefs.state, const UiState());
  });

  test('settings are saved at once and survive a restart', () {
    final prefs = Preferences(PreferencesStore(dir, log));
    prefs.updateSettings(
      (s) => s.copyWith(themeMode: ThemeMode.dark, reopenLastProject: false),
    );
    final again = Preferences(PreferencesStore(dir, log));
    expect(again.settings.themeMode, ThemeMode.dark);
    expect(again.settings.reopenLastProject, isFalse);
    expect(again.settings.checkForUpdatesOnLaunch, isTrue);
  });

  test(
    'state is saved after a pause, or on flush, and survives a restart',
    () async {
      final prefs = Preferences(
        PreferencesStore(dir, log),
        saveDelay: const Duration(milliseconds: 40),
      );
      const frame = WindowFrame(10, 20, 1200, 800);
      prefs.updateState((s) => s.copyWith(leftWidth: 300, window: frame));
      prefs.updateState((s) => s.copyWith(leftWidth: 310));
      expect(File(p.join(dir.path, 'state.json')).existsSync(), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      final again = Preferences(PreferencesStore(dir, log));
      expect(again.state.leftWidth, 310);
      expect(again.state.window, frame);

      prefs.updateState((s) => s.copyWith(lastProjectId: () => 'abc'));
      prefs.flush();
      expect(
        Preferences(PreferencesStore(dir, log)).state.lastProjectId,
        'abc',
      );
    },
  );

  test('the tabs a project had open are kept by its folder, in the app\'s own state', () {
    final prefs = Preferences(PreferencesStore(dir, log));
    prefs.updateState(
      (s) => s.copyWith(
        tabs: {
          '/work/pets': const SavedTabs(
            open: ['model:a', 'model:b'],
            active: 'model:b',
          ),
        },
      ),
    );
    prefs.flush();
    final saved = Preferences(PreferencesStore(dir, log)).state.tabs;
    expect(saved['/work/pets']!.open, ['model:a', 'model:b']);
    expect(saved['/work/pets']!.active, 'model:b');
    // What cannot be read is dropped, not guessed: a tab that is not in the list is no active tab.
    File(p.join(dir.path, 'state.json')).writeAsStringSync(
      '{"tabs": {"/a": {"open": ["model:x", 3, ""], "active": "model:zzz"}, "/b": 5, "/c": {"open": "no"}}}',
    );
    final read = Preferences(PreferencesStore(dir, log)).state.tabs;
    expect(read.keys, ['/a']);
    expect(read['/a']!.open, ['model:x']);
    expect(read['/a']!.active, isNull);
  });

  test('an unchanged value is not written again', () {
    final prefs = Preferences(PreferencesStore(dir, log));
    prefs.updateState(
      (s) => s.copyWith(window: const WindowFrame(1, 2, 900, 600)),
    );
    prefs.flush();
    final file = File(p.join(dir.path, 'state.json'));
    file.deleteSync();
    // The window frame is a nested value; equal states must still compare equal.
    prefs.updateState(
      (s) => s.copyWith(window: const WindowFrame(1, 2, 900, 600)),
    );
    prefs.flush();
    expect(file.existsSync(), isFalse);
  });

  test('a corrupt file is moved aside and defaults are used', () {
    File(p.join(dir.path, 'settings.json')).writeAsStringSync('{not json');
    File(p.join(dir.path, 'state.json')).writeAsStringSync('[1, 2]');
    final prefs = Preferences(PreferencesStore(dir, log));
    expect(prefs.settings, const AppSettings());
    expect(prefs.state, const UiState());
    expect(
      File(p.join(dir.path, 'settings.json.corrupt')).existsSync(),
      isTrue,
    );
    expect(File(p.join(dir.path, 'state.json.corrupt')).existsSync(), isTrue);
    expect(
      log.lines.where((l) => l.contains('PREFERENCES_RESET')),
      hasLength(2),
    );
  });

  test('invalid values fall back or are clamped, valid ones are kept', () {
    File(p.join(dir.path, 'settings.json')).writeAsStringSync(
      jsonEncode({
        'themeMode': 'neon',
        'checkForUpdatesOnLaunch': 'yes',
        'reopenLastProject': false,
      }),
    );
    File(p.join(dir.path, 'state.json')).writeAsStringSync(
      jsonEncode({
        'leftWidth': 99999,
        'rightWidth': 'wide',
        'bottomHeight': -5,
        'showLeft': false,
        'window': {'x': 0, 'y': 0, 'width': 10, 'height': 10},
        'lastProjectId': '',
      }),
    );
    final prefs = Preferences(PreferencesStore(dir, log));
    expect(prefs.settings.themeMode, ThemeMode.system);
    expect(prefs.settings.checkForUpdatesOnLaunch, isTrue);
    expect(prefs.settings.reopenLastProject, isFalse);
    expect(prefs.state.leftWidth, UiState.leftRange.$2);
    expect(prefs.state.rightWidth, const UiState().rightWidth);
    expect(prefs.state.bottomHeight, UiState.bottomRange.$1);
    expect(prefs.state.showLeft, isFalse);
    expect(prefs.state.window, isNull, reason: 'too small to be a window');
    expect(prefs.state.lastProjectId, isNull);
  });

  test(
    'saving leaves no temporary file and reports failure without throwing',
    () {
      final store = PreferencesStore(dir, log);
      expect(store.saveSettings(const AppSettings()), isTrue);
      expect(dir.listSync().map((e) => p.basename(e.path)), ['settings.json']);

      // A file where the directory should be makes every write fail.
      final blocked = File(p.join(dir.path, 'blocked'))..writeAsStringSync('');
      final broken = PreferencesStore(Directory(blocked.path), log);
      expect(broken.saveState(const UiState()), isFalse);
      expect(
        log.lines.any((l) => l.contains('PREFERENCES_SAVE_FAILED')),
        isTrue,
      );
    },
  );

  test('window frames reject non-finite and missing numbers', () {
    expect(WindowFrame.fromJson({'x': 1, 'y': 2, 'width': 900}), isNull);
    expect(
      WindowFrame.fromJson({
        'x': double.nan,
        'y': 0,
        'width': 900,
        'height': 600,
      }),
      isNull,
    );
    expect(WindowFrame.fromJson('nope'), isNull);
    expect(
      WindowFrame.fromJson({'x': -50, 'y': 20, 'width': 900, 'height': 600}),
      const WindowFrame(-50, 20, 900, 600),
    );
  });

  test('saved files carry a schema version', () {
    PreferencesStore(dir, log).saveSettings(const AppSettings());
    expect(jsonDecode(read('settings.json'))['version'], 1);
  });
}
