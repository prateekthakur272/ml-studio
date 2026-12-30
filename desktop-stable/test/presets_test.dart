import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/buttons.dart';
import 'package:ml_studio_desktop/features/presets/preset_view.dart';
import 'package:ml_studio_desktop/features/presets/presets_controller.dart';
import 'package:ml_studio_desktop/features/workflows/workflows_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';

import 'support.dart';

class _Backend implements PresetsBackend {
  final saved = <String, Preset>{};
  final deleted = <String>[];
  String? failWith;

  String _key(String kind, String name) => '$kind/$name';

  @override
  Future<({List<Preset> presets, List<String> problems})> list(
    String projectId,
  ) async => (
    presets: [for (final p in saved.values) p.copy()],
    problems: const <String>[],
  );

  @override
  Future<void> save(String projectId, Preset preset) async {
    if (failWith != null) {
      throw AppError(ErrorCode.invalidRequest, failWith!, component: 't');
    }
    saved[_key(preset.kind, preset.name)] = preset.copy();
  }

  @override
  Future<void> delete(String projectId, String kind, String name) async {
    deleted.add(_key(kind, name));
    saved.remove(_key(kind, name));
  }
}

void main() {
  late _Backend backend;
  late PresetsController controller;

  setUp(() async {
    backend = _Backend();
    backend.saved['train/fast'] = Preset(
      kind: 'train',
      name: 'fast',
      description: 'A quick try',
      config: {...defaultsFor('train'), 'epochs': 2},
    );
    controller = PresetsController(backend);
    await controller.load('p');
  });

  group('the controller', () {
    test('lists the presets of a project and finds one', () {
      expect(controller.presetsOf('p').single.name, 'fast');
      expect(
        controller.preset('p', 'train', 'fast')!.description,
        'A quick try',
      );
      expect(controller.preset('p', 'evaluate', 'fast'), isNull);
      expect(controller.preset('p', 'train', 'fast')!.tab, 'preset:train/fast');
    });

    test('makes one with the settings a new run starts with, and refuses what the host refuses', () async {
      expect(
        await controller.create(
          'p',
          'evaluate',
          'strict',
          defaultsFor('evaluate'),
        ),
        isNull,
      );
      expect(backend.saved['evaluate/strict']!.config['confidence'], 0.25);
      backend.failWith = 'That name is taken.';
      expect(
        await controller.create('p', 'train', 'x', {}),
        'That name is taken.',
      );
    });

    test('saving under another name replaces the old file', () async {
      final renamed = Preset(
        kind: 'train',
        name: 'faster',
        config: {'epochs': 1},
      );
      expect(await controller.save('p', renamed, replacing: 'fast'), isNull);
      expect(backend.saved.keys, ['train/faster']);
      expect(backend.deleted, ['train/fast']);
    });
  });

  group('the panel', () {
    var renamed = '';
    var deleted = false;

    Future<void> pump(
      WidgetTester tester, {
      String kind = 'train',
      String name = 'fast',
    }) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      renamed = '';
      deleted = false;
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          PresetView(
            controller: controller,
            projectId: 'p',
            kind: kind,
            name: name,
            datasetNames: const ['pets'],
            onRenamed: (p) => renamed = p.name,
            onDeleted: () => deleted = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    bool enabled(WidgetTester tester, String key) =>
        tester.widget<Btn>(find.byKey(ValueKey(key))).onClick != null;

    testWidgets('shows the settings as fields and saves a change', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('A quick try'), findsOneWidget);
      expect(enabled(tester, 'preset-save'), isFalse);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('preset/epochs')),
          matching: find.byType(TextField),
        ),
        '4',
      );
      await tester.pump();
      expect(enabled(tester, 'preset-save'), isTrue);
      await tester.tap(find.byKey(const ValueKey('preset-save')));
      await tester.pumpAndSettle();
      expect(backend.saved['train/fast']!.config['epochs'], 4);
      expect(backend.saved['train/fast']!.description, 'A quick try');
    });

    testWidgets('a half-typed number is told and not saved', (tester) async {
      await pump(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('preset/epochs')),
          matching: find.byType(TextField),
        ),
        'two',
      );
      await tester.pump();
      expect(
        find.textContaining('The preset: Epochs must be a whole number'),
        findsOneWidget,
      );
      expect(enabled(tester, 'preset-save'), isFalse);
    });

    testWidgets(
      'a bad name cannot be saved, and a good new one renames the preset',
      (tester) async {
        await pump(tester);
        final name = find.descendant(
          of: find.byKey(const ValueKey('preset-name')),
          matching: find.byType(TextField),
        );
        await tester.enterText(name, 'no/slash');
        await tester.pump();
        expect(find.textContaining('The name is 1 to 60'), findsOneWidget);
        expect(enabled(tester, 'preset-save'), isFalse);
        await tester.enterText(name, 'quicker');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('preset-save')));
        await tester.pumpAndSettle();
        expect(backend.saved.keys, ['train/quicker']);
        expect(renamed, 'quicker');
      },
    );

    testWidgets('an evaluation preset has the evaluation fields', (
      tester,
    ) async {
      backend.saved['evaluate/strict'] = Preset(
        kind: 'evaluate',
        name: 'strict',
        config: defaultsFor('evaluate'),
      );
      await controller.load('p');
      await pump(tester, kind: 'evaluate', name: 'strict');
      expect(find.text('Confidence'), findsOneWidget);
      expect(find.text('Architecture'), findsNothing);
    });

    testWidgets('a kind with no form is listed, not edited', (tester) async {
      backend.saved['convert/plain'] = Preset(
        kind: 'convert',
        name: 'plain',
        config: {
          'input_shape': [1, 3, 8, 8],
        },
      );
      await controller.load('p');
      await pump(tester, kind: 'convert', name: 'plain');
      expect(find.textContaining('has no form yet'), findsOneWidget);
      expect(find.text('input_shape'), findsOneWidget);
    });

    testWidgets('deleting asks first', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('preset-delete')));
      await tester.pumpAndSettle();
      expect(backend.deleted, isEmpty);
      await tester.tap(find.byKey(const ValueKey('preset-delete-confirm')));
      await tester.pumpAndSettle();
      expect(backend.deleted, ['train/fast']);
      expect(deleted, isTrue);
    });

    testWidgets('one that is gone says so', (tester) async {
      await pump(tester, name: 'ghost');
      expect(
        find.textContaining('not in the project any more'),
        findsOneWidget,
      );
    });
  });
}
