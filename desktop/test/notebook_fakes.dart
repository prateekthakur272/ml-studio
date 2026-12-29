import 'dart:async';

import 'package:ml_studio_desktop/features/notebooks/notebook_backend.dart';
import 'package:ml_studio_desktop/features/notebooks/notebooks_controller.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

CellEvent event(Map<String, Object?> json) =>
    CellEvent(json['type']! as String, json);

class FakeNotebookBackend implements NotebookBackend {
  @override
  bool ready = true;
  var kernel = const KernelState(state: 'none');
  final started = <(String, String, String, Map<String, String>)>[];
  final ran = <String>[];
  var restarts = 0;

  /// The sandbox policy each start or restart was given.
  final sandboxes = <Map<String, Object?>>[];
  var interrupts = 0;

  /// What each cell's code does, by its text.
  final script = <String, List<Map<String, Object?>>>{};
  Completer<void>? hold;

  @override
  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir = '',
    Map<String, String> environment = const {},
    Map<String, Object?> sandbox = const {},
  }) async {
    started.add((notebook, python, workingDir, environment));
    sandboxes.add(sandbox);
    return kernel = KernelState(
      state: 'idle',
      python: python,
      sandbox: 'confined',
    );
  }

  @override
  Stream<CellEvent> execute(String notebook, String code) async* {
    ran.add(code);
    if (hold != null && code == 'slow') await hold!.future;
    var count = ran.length;
    yield event({'type': 'input', 'execution_count': count});
    for (final e in script[code] ?? const <Map<String, Object?>>[]) {
      yield event(e);
    }
    final failed = (script[code] ?? const []).any((e) => e['type'] == 'error');
    yield event({
      'type': 'done',
      'status': failed ? 'error' : 'ok',
      'execution_count': count,
    });
  }

  @override
  Future<KernelState> interrupt(String notebook) async {
    interrupts++;
    hold?.complete();
    return kernel;
  }

  @override
  Future<KernelState> restart(
    String notebook, {
    Map<String, Object?> sandbox = const {},
  }) async {
    restarts++;
    sandboxes.add(sandbox);
    return kernel;
  }

  @override
  Future<KernelState> stop(String notebook) async =>
      kernel = const KernelState(state: 'none');

  @override
  Future<KernelState> state(String notebook) async => kernel;
}

class MemoryNotebookSettings implements NotebookSettingsStore {
  final saved = <String, Map<String, Object?>>{};
  @override
  Map<String, Object?> load(String projectRoot) => {...?saved[projectRoot]};
  @override
  void save(String projectRoot, Map<String, Object?> settings) =>
      saved[projectRoot] = {...settings};
}
