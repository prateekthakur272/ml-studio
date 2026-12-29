import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import '../../../desktop/test/support.dart';
import 'system.dart';

/// The app's task handling against the built runtime.
void main() {
  late WorkerManager worker;
  late MemoryTasks repository;
  late TasksController controller;

  setUp(() async {
    worker = WorkerManager(systemRuntime());
    repository = MemoryTasks();
    controller = TasksController(repository, worker, quietLog());
    await worker.start();
    worker.project = await systemProject();
    expect(worker.state, WorkerState.ready, reason: worker.error?.details);
  });
  tearDown(() async {
    controller.dispose();
    await worker.dispose();
  });

  test('persists each transition of a completed task', () async {
    await controller.runSelfTest(steps: 2, stepSeconds: 0);
    expect(repository.history, [
      TaskStatus.created,
      TaskStatus.queued,
      TaskStatus.starting,
      TaskStatus.running,
      TaskStatus.completed,
    ]);
  });

  test('cancels through the worker', () async {
    final run = controller.runSelfTest(steps: 100, stepSeconds: 1);
    await _until(() => controller.tasks.first.status == TaskStatus.running);
    await controller.cancel(controller.tasks.first.id);
    await run;
    expect(controller.tasks.first.status, TaskStatus.cancelled);
  });

  test('a killed worker interrupts the task', () async {
    final run = controller.runSelfTest(steps: 100, stepSeconds: 1);
    await _until(() => controller.tasks.first.status == TaskStatus.running);
    Process.killPid(worker.processId!, ProcessSignal.sigkill);
    await run;
    expect(controller.tasks.first.status, TaskStatus.interrupted);
    expect(controller.tasks.first.errorJson, contains('WORKER_DISCONNECTED'));
  });
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('condition not reached');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
