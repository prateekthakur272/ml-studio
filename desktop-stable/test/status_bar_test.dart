import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app_services.dart';
import 'package:ml_studio_desktop/core/storage/preferences.dart';
import 'package:ml_studio_desktop/core/updates/update_checker.dart';
import 'package:ml_studio_desktop/features/packages/env_activity.dart';
import 'package:ml_studio_desktop/features/packages/env_status.dart';
import 'package:ml_studio_desktop/features/runtime/worker_status.dart';
import 'package:ml_studio_desktop/features/updates/update_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

Widget _app(AppServices services, Widget child) => AppServicesScope(
  services: services,
  child: MaterialApp(home: Scaffold(body: child)),
);

void main() {
  testWidgets(
    'the status bar shows what the host is doing to the project\'s Python, and nothing when idle',
    (tester) async {
      final events = StreamController<({String name, Object? payload})>();
      addTearDown(events.close);
      final preferences = Preferences.inMemory();
      final services = AppServices(
        preferences: preferences,
        updates: UpdateController(
          checker: UpdateChecker(),
          preferences: preferences,
          currentVersion: () => '1.0.0',
        ),
        envActivity: EnvActivity(events.stream),
      );
      await tester.pumpWidget(_app(services, const EnvStatus(projectId: 'p1')));
      expect(find.byKey(const ValueKey('env-status')), findsNothing);

      events.add((
        name: 'env://progress',
        payload: {'projectId': 'p1', 'line': 'Installing torch, onnx…'},
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Installing torch, onnx…'), findsOneWidget);

      // Another project's work is not shown on this one.
      events.add((
        name: 'env://progress',
        payload: {'projectId': 'p2', 'line': 'Other'},
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Other'), findsNothing);

      events.add((
        name: 'env://finished',
        payload: {'projectId': 'p1', 'error': null},
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('env-status')), findsNothing);
    },
  );

  testWidgets(
    'the status bar says whether the runtime is up, and a click starts a stopped or failed one',
    (tester) async {
      final services = AppServices.inert();
      final worker = WorkerManager(null);
      addTearDown(worker.dispose);
      await tester.pumpWidget(_app(services, WorkerStatus(worker: worker)));
      expect(find.text('Runtime idle'), findsOneWidget);

      // No host library here: starting fails, and the bar says so.
      await tester.tap(find.byKey(const ValueKey('worker-status')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Runtime failed'), findsOneWidget);
    },
  );

  test(
    'a call that needs the runtime starts it, and says why when it cannot',
    () async {
      final worker = WorkerManager(null);
      addTearDown(worker.dispose);
      expect(worker.state, WorkerState.stopped);
      await expectLater(worker.ensureClient(), throwsA(isA<AppError>()));
      // It tried: the manager is now failed, with the reason, not idle with a "start it yourself".
      expect(worker.state, WorkerState.failed);
      expect(worker.error?.message, contains('host library'));
    },
  );
}
