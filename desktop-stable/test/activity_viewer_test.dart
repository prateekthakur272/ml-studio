import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/features/activity/activity_viewer.dart';

import 'support.dart';

void main() {
  Future<void> pump(WidgetTester tester, List<Activity> activities) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      withServices(
        FakeServices(),
        Center(
          child: ActivityViewer(
            activities: activities,
            idle: const ['Pets', 'Environment'],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('says where you are when nothing is going on', (tester) async {
    await pump(tester, const []);
    expect(find.text('Pets  ›  Environment'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-progress')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('activity-viewer')));
    await tester.pump();
    expect(find.byKey(const ValueKey('activity-list')), findsNothing);
  });

  testWidgets('shows what is going on, how far, and that there is more', (
    tester,
  ) async {
    await pump(tester, const [
      Activity(
        id: 'a',
        title: 'Training colours',
        detail: 'epoch 3 of 10',
        progress: 0.3,
      ),
      Activity(id: 'b', title: 'Setting up Python'),
    ]);
    expect(find.text('Training colours  ·  epoch 3 of 10'), findsOneWidget);
    expect(find.text('30%'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-progress')), findsOneWidget);
    expect(find.text('Pets  ›  Environment'), findsNothing);
  });

  testWidgets('a click lists them all, and one can be cancelled from there', (
    tester,
  ) async {
    var cancelled = 0;
    await pump(tester, [
      Activity(
        id: 'a',
        title: 'Training colours',
        progress: 0.3,
        onCancel: () => cancelled++,
      ),
      const Activity(
        id: 'b',
        title: 'Setting up Python',
        detail: 'Installing torch…',
      ),
    ]);
    await tester.tap(find.byKey(const ValueKey('activity-viewer')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('activity-list')), findsOneWidget);
    expect(find.text('Installing torch…'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('cancel-b')),
      findsNothing,
      reason: 'it cannot be cancelled',
    );
    await tester.tap(find.byKey(const ValueKey('cancel-a')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cancelled, 1);
    expect(find.byKey(const ValueKey('activity-list')), findsNothing);
  });
}
