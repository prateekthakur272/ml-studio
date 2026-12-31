import 'dart:async';

import 'host_client.dart';
import 'runtime_client.dart' show TaskUpdate;

import 'package:ml_studio_domain/ml_studio_domain.dart';

/// What a run the host keeps reports as it goes, as the updates the app's
/// screens already read: progress, the rows of numbers a training reports, the
/// lines it prints, and how it ended. Ends when the run does.
///
/// The host says "something changed" (`runs://changed`) and this looks at the
/// run then; it also looks now and then in case one was missed.
Stream<TaskUpdate> followRun(HostClient host, String runId) async* {
  final changes = StreamController<void>.broadcast();
  final sub = host.events
      .where((e) => e.name == 'runs://changed')
      .listen((_) => changes.add(null));
  try {
    yield const TaskUpdate(status: TaskStatus.running, progress: 0);
    var rows = 0;
    var lastLine = '';
    var toldFolder = false;
    while (true) {
      final run = (await host.call('run_get', {'runId': runId}) as Map)
          .cast<String, Object?>();
      final metrics = (run['metrics'] as List?) ?? const [];
      if (!toldFolder) {
        toldFolder = true;
        yield TaskUpdate(runDir: run['runDir'] as String?);
      }
      for (; rows < metrics.length; rows++) {
        yield TaskUpdate(
          metrics: (metrics[rows] as Map).cast<String, Object?>(),
        );
      }
      final lines = '${run['logTail'] ?? ''}'
          .split('\n')
          .where((l) => l.isNotEmpty)
          .toList();
      final from = lastLine.isEmpty ? -1 : lines.lastIndexOf(lastLine);
      for (final line in lines.skip(from + 1)) {
        yield TaskUpdate(log: line);
      }
      if (lines.isNotEmpty) lastLine = lines.last;
      yield TaskUpdate(progress: (run['progress'] as num?)?.toDouble());
      switch (run['status']) {
        case 'completed':
          yield TaskUpdate(
            status: TaskStatus.completed,
            progress: 1,
            output: run['output'] as String?,
            details: (run['details'] as Map?)?.cast<String, Object?>(),
          );
          return;
        case 'failed' || 'interrupted':
          yield TaskUpdate(
            status: TaskStatus.failed,
            error: '${run['error'] ?? 'The run failed.'}',
          );
          return;
        case 'cancelled':
          yield const TaskUpdate(status: TaskStatus.cancelled);
          return;
      }
      await changes.stream.first.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    }
  } finally {
    await sub.cancel();
    await changes.close();
  }
}
