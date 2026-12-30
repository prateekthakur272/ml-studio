import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/components/charts.dart';

import 'support.dart';

void main() {
  final rows = [
    ('network port', 378, 'train 300 · val 50 · test 28'),
    ('cable', 312, 'train 250 · val 40 · test 22'),
    ('management port', 0, ''),
  ];

  for (final width in [260.0, 340.0, 420.0, 700.0]) {
    testWidgets('rows fit a card $width wide, with or without their notes', (
      tester,
    ) async {
      await tester.pumpWidget(
        withServices(
          FakeServices(),
          Center(
            child: SizedBox(
              width: width,
              child: BarList(rows: rows),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('network port'), findsOneWidget);
    });
  }

  testWidgets('a wide card shows the notes, a narrow one leaves them out', (
    tester,
  ) async {
    Future<void> at(double width) => tester.pumpWidget(
      withServices(
        FakeServices(),
        Center(
          child: SizedBox(
            width: width,
            child: BarList(rows: rows),
          ),
        ),
      ),
    );
    await at(700);
    expect(find.textContaining('train 300'), findsOneWidget);
    await at(300);
    expect(find.textContaining('train 300'), findsNothing);
  });
}
