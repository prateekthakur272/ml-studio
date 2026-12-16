import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:test/test.dart';

TaskRecord _task() => TaskRecord(
  id: 't',
  taskType: 'x',
  status: TaskStatus.created,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('follows the lifecycle to completion', () {
    var task = _task();
    for (final next in [
      TaskStatus.queued,
      TaskStatus.starting,
      TaskStatus.running,
      TaskStatus.completed,
    ]) {
      task = task.transition(next, at: DateTime.utc(2027));
    }
    expect(task.status.isTerminal, isTrue);
    expect(task.progress, 1);
  });

  test('rejects invalid transitions', () {
    expect(
      () => _task().transition(TaskStatus.completed, at: DateTime.utc(2027)),
      throwsStateError,
    );
  });

  test('terminal states have no way out', () {
    for (final status in TaskStatus.values.where((s) => s.isTerminal)) {
      for (final next in TaskStatus.values) {
        expect(status.canTransitionTo(next), isFalse);
      }
    }
  });

  test('every unfinished state can be interrupted', () {
    for (final status in TaskStatus.values.where((s) => !s.isTerminal)) {
      expect(status.canTransitionTo(TaskStatus.interrupted), isTrue);
    }
  });
}
