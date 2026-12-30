import '../core/persistence/workspace_state.dart';

/// One project's [WorkspaceState] while it is open: what was saved when it was opened ([saved]), what it is now
/// ([state]), and the store that writes changes after a short wait.
class WorkspaceKeeper {
  WorkspaceKeeper(String projectRoot) : store = WorkspaceStore(projectRoot) {
    saved = store.load();
    state = saved ?? const WorkspaceState();
  }

  final WorkspaceStore store;

  /// What the file held when the project was opened; null if it held nothing usable.
  late final WorkspaceState? saved;
  late WorkspaceState state;

  void update(WorkspaceState Function(WorkspaceState) change) {
    final next = change(state);
    if (next == state) return;
    state = next;
    store.save(next);
  }

  /// Writes what is waiting (the project is closing).
  void dispose() => store.flush();
}
