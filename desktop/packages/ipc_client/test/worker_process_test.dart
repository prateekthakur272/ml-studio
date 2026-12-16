import 'dart:io';

import 'package:ml_studio_domain/ml_studio_domain.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Process handling that needs no runtime.
void main() {
  test('explains a missing environment', () async {
    final unconfigured = WorkerManager(null);
    await unconfigured.start();
    expect(unconfigured.state, WorkerState.failed);
    expect(unconfigured.error!.code, ErrorCode.dependencyMissing);
    await unconfigured.dispose();
  });

  test('times out and kills a worker that never becomes ready', () async {
    final directory = Directory.systemTemp.createTempSync('mlsfake');
    addTearDown(() => directory.deleteSync(recursive: true));
    final launcher = File('${directory.path}/launcher')
      // `exec`, so killing the launcher leaves nothing behind.
      ..writeAsStringSync('#!/bin/sh\nexec sleep 60\n');
    Process.runSync('chmod', ['+x', launcher.path]);
    final hung = WorkerManager(
      WorkerConfig(binder: launcher.path),
      startTimeout: const Duration(seconds: 1),
    );
    await hung.start();
    expect(hung.state, WorkerState.failed);
    expect(hung.processId, isNull);
    await hung.dispose();
  }, skip: Platform.isWindows ? 'needs a shell script launcher' : null);

  test('finds the binder beside the app or in a developer build', () {
    final directory = Directory.systemTemp.createTempSync('mlsfind');
    addTearDown(() => directory.deleteSync(recursive: true));
    WorkerConfig? find({String? beside, List<String> from = const []}) =>
        WorkerConfig.discover(
          searchFrom: from,
          executableDirectory: beside,
          environment: {},
        );
    String place(String relative) =>
        (File('${directory.path}/$relative')..createSync(recursive: true)).path;

    expect(find(from: [directory.path]), isNull);
    // Where a developer build of the binder lands: a location, not its source.
    final built = place(
      p.joinAll(['binder', 'build', WorkerConfig.binderName]),
    );
    expect(find(from: ['${directory.path}/a/b'])?.binder, built);
    // A release build searches no parent folders.
    expect(find(), isNull);
    final helper = place('App/Contents/Helpers/${WorkerConfig.binderName}');
    expect(
      find(beside: '${directory.path}/App/Contents/MacOS')?.binder,
      helper,
    );
  });
}
