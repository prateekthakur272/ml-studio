import 'dart:async';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

/// What notebooks need from the worker, so tests can fake it.
abstract interface class NotebookBackend {
  bool get ready;

  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir,
    Map<String, String> environment,
    Map<String, Object?> sandbox,
  });

  /// What the cell prints and shows, ending with `done`. Cancelling the
  /// listener interrupts the cell.
  Stream<CellEvent> execute(String notebook, String code);

  Future<KernelState> interrupt(String notebook);
  Future<KernelState> restart(String notebook, {Map<String, Object?> sandbox});
  Future<KernelState> stop(String notebook);
  Future<KernelState> state(String notebook);
}

/// Notebooks through the host (`crates/studio-host`) instead of the worker. The
/// host picks the kernel's Python, working folder and sandbox from the project
/// (its approved manifest and what the person allowed), so the values the app
/// passes to [start] and [restart] are not used.
class HostNotebookBackend implements NotebookBackend {
  HostNotebookBackend(this.host, this.projects);

  final HostClient host;
  final HostProjects projects;

  @override
  bool get ready => true;

  /// The host names a notebook by its project and its path inside it.
  Future<Map<String, Object?>> _args(String notebook) async => {
    'projectId': await projects.idOf(notebook),
    'path': p.relative(notebook, from: HostProjects.rootOf(notebook)),
  };

  /// The app asks the person before it runs anything (its own trust gate), so a
  /// notebook that gets here was trusted; the host keeps its own record of that
  /// (a hash of the file as it is now) and wants it too.
  Future<void> _trusted(String notebook) async {
    final args = await _args(notebook);
    if (await host.call('notebook_trusted', args) != true) {
      await host.call('notebook_trust', args);
    }
  }

  Future<KernelState> _kernel(String command, String notebook) async {
    try {
      final reply = await host.call(
        command,
        await _args(notebook),
      ) as Map<String, dynamic>;
      return KernelState(
        state: reply['state'] as String? ?? 'none',
        python: reply['python'] as String? ?? '',
        pythonVersion: reply['pythonVersion'] as String? ?? '',
        problem: reply['problem'] as String? ?? '',
        sandbox: reply['sandbox'] as String? ?? '',
      );
    } on Object catch (error) {
      throw appErrorOf(error, component: 'notebooks');
    }
  }

  @override
  Future<KernelState> start(
    String notebook, {
    required String python,
    String workingDir = '',
    Map<String, String> environment = const {},
    Map<String, Object?> sandbox = const {},
  }) async {
    try {
      await _trusted(notebook);
    } on Object catch (error) {
      throw appErrorOf(error, component: 'notebooks');
    }
    return _kernel('notebook_start', notebook);
  }

  @override
  Stream<CellEvent> execute(String notebook, String code) {
    HostChannelCall? call;
    var finished = false;
    late final StreamController<CellEvent> out;
    out = StreamController<CellEvent>(
      onListen: () async {
        try {
          await _trusted(notebook);
          final args = {...await _args(notebook), 'code': code};
          final opened = call = host.openChannel('notebook_execute', args);
          opened.items.listen((item) {
            if (item is String && !out.isClosed) {
              out.add(CellEvent.parse(item));
            }
          });
          // What the kernel printed arrives before the call's own end.
          await opened.result;
        } on Object catch (error) {
          if (!out.isClosed) {
            out.addError(appErrorOf(error, component: 'notebooks'));
          }
        } finally {
          finished = true;
          call?.close();
          await out.close();
        }
      },
      // Cancelling the listener interrupts the cell.
      onCancel: () async {
        if (!finished) {
          try {
            await _kernel('notebook_interrupt', notebook);
          } on Object {
            // The cell may have ended just now; nothing to interrupt.
          }
        }
        call?.close();
      },
    );
    return out.stream;
  }

  @override
  Future<KernelState> interrupt(String notebook) =>
      _kernel('notebook_interrupt', notebook);

  @override
  Future<KernelState> restart(
    String notebook, {
    Map<String, Object?> sandbox = const {},
  }) => _kernel('notebook_restart', notebook);

  @override
  Future<KernelState> stop(String notebook) =>
      _kernel('notebook_stop', notebook);

  @override
  Future<KernelState> state(String notebook) =>
      _kernel('notebook_kernel_state', notebook);
}
