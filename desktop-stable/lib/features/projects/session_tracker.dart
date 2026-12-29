import '../../core/log.dart';
import '../../core/storage/preferences.dart';
import 'projects_controller.dart';

/// Remembers which project is open and reopens it at the next launch.
class SessionTracker {
  SessionTracker(this._projects, this._preferences, [this._log]);

  final ProjectsController _projects;
  final Preferences _preferences;
  final LogStore? _log;

  /// Opens the remembered project if the setting is on and it still exists.
  /// Call after the project list has loaded and before [start].
  Future<void> restore() async {
    if (!_preferences.settings.reopenLastProject) return;
    final id = _preferences.state.lastProjectId;
    if (id == null || _projects.project(id) == null) return;
    if (await _projects.open(id)) {
      _log?.record('info', 'session', 'SESSION_RESTORED', 'reopened a project');
    }
  }

  /// Starts following the active project.
  void start() => _projects.addListener(_sync);

  void dispose() => _projects.removeListener(_sync);

  void _sync() {
    final project = _projects.activeProject;
    if (_projects.activeTab == null) {
      // Back on the start screen: do not reopen next time.
      _remember(null);
    } else if (project != null) {
      _remember(project.id);
    }
    // Otherwise a non-project tab (Settings) is showing; keep what we had.
  }

  void _remember(String? id) {
    if (_preferences.state.lastProjectId == id) return;
    _preferences.updateState((s) => s.copyWith(lastProjectId: () => id));
  }
}
