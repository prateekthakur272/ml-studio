import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/packages/env_activity.dart';

void main() {
  test(
    'a project shows as busy from its first progress line until it finishes',
    () async {
      final events = StreamController<({String name, Object? payload})>();
      final activity = EnvActivity(events.stream);
      addTearDown(() async {
        activity.dispose();
        await events.close();
      });
      var changes = 0;
      activity.addListener(() => changes++);
      expect(activity.isBusy('p1'), isFalse);

      events.add((
        name: 'env://progress',
        payload: {'projectId': 'p1', 'line': 'Getting Python 3.12…'},
      ));
      await Future<void>.delayed(Duration.zero);
      expect(activity.isBusy('p1'), isTrue);
      expect(activity.lineOf('p1'), 'Getting Python 3.12…');
      expect(
        activity.isBusy('p2'),
        isFalse,
        reason: 'another project is not affected',
      );

      events.add((
        name: 'env://progress',
        payload: {'projectId': 'p1', 'line': '  '},
      ));
      await Future<void>.delayed(Duration.zero);
      expect(
        activity.lineOf('p1'),
        'Getting Python 3.12…',
        reason: 'a blank line keeps the last one',
      );

      events.add((
        name: 'env://finished',
        payload: {'projectId': 'p1', 'error': null},
      ));
      await Future<void>.delayed(Duration.zero);
      expect(activity.isBusy('p1'), isFalse);
      expect(changes, 3);
    },
  );
}
