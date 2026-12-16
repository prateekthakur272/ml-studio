import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/illustrations.dart';
import 'package:ml_studio_desktop/theme/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'every illustration paints in the ${dark ? 'dark' : 'light'} palette',
      (tester) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: PalScope(
              pal: MlStudioTheme.palFor(dark),
              child: Wrap(
                children: [
                  for (final kind in IllustrationKind.values)
                    Illustration(kind, size: 80),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byType(Illustration),
          findsNWidgets(IllustrationKind.values.length),
        );
      },
    );
  }

  testWidgets('illustrations are decoration, hidden from screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PalScope(
          pal: MlStudioTheme.palFor(false),
          child: const Illustration(IllustrationKind.success),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(Illustration),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
    handle.dispose();
  });

  test('the painter repaints only when its inputs change', () {
    final a = IllustrationPainter(IllustrationKind.empty, lightPal);
    expect(
      a.shouldRepaint(IllustrationPainter(IllustrationKind.empty, lightPal)),
      isFalse,
    );
    expect(
      a.shouldRepaint(IllustrationPainter(IllustrationKind.error, lightPal)),
      isTrue,
    );
    expect(
      a.shouldRepaint(IllustrationPainter(IllustrationKind.empty, darkPal)),
      isTrue,
    );
  });
}
