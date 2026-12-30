# Phase 11: project metadata lives in the project

> Amended by phase 13 (D-070): the layout and UI state the first version put in the project are the app's and went back to it.

The IDE keeps only where each project is (D-067). Details: `storage.md`.

## What changed

- `crates/studio-core`: the app database has `project_paths(root_path, last_opened_at)` and no table about a project's
  contents. Each project's own database is `<project>/.mlstudio/state.db` (`project_db.rs`), opened by the project's id.
  The stores for runs, workflow runs, the registry, the workspace layout, UI state, processes, notebook trust, manifest
  approval, granted paths, dataset mounts and the interpreter choice keep their methods and now work on that database.
  Calls that name only a record (`runs.get(id)`) find its project.
- Approvals are sealed: a keyed hash (`Seal`, key in `<app data>/trust.json`) over the record. A record without this
  machine's seal is ignored, so a cloned or downloaded project cannot approve itself; a project folder copied on this
  machine gets a new id.
- `legacy.rs` moves what an older app database held into the folders at start (approvals sealed again) and drops the old
  tables once every project has moved.
- Removing a project from the list keeps its records; opening the folder again brings them back.
- The Tauri page keeps breakpoints in the project (`project_state_get`/`project_state_set`), not in the web view's storage.
  New projects get `.mlstudio/state.db*` in their `.gitignore`.
- Flutter app (`desktop-stable`): its app database (schema 5) keeps `project_paths`; a project's id, name and dates are
  read from its manifest (`.mlstudio/project.json`) and its data stays in its own `project.db`. `folder_migration.dart`
  moves what older releases kept in the app database into the folders at start.

## Verified

- `studio-core`: 45 tests, including: the app database holds no project contents; a folder sealed on one machine brings
  no approvals to another (and a hand-written record with a bad seal grants nothing) while runs and the layout come
  along; a copied folder is a project of its own; an older app database is imported and dropped; UI state round trip.
- Host 115 tests, Tauri frontend 333, Flutter 374 (including a test that moves an old app database into a folder), and
  the real host-backed Flutter runs (environment and notebook, dataset, training, runtime client).

## Not verified, and limits

- Neither app was used by hand on a real existing app database.
- The Tauri host and the Flutter app each give a project an id of their own (`state.db` and `project.json`); they do not
  share one. A project opened by both has two ids, and each app's records stay under its own.
- The Flutter app still remembers the last project it had open by id in its UI state file (a pointer, not metadata).
- The processes table in the app database remains for processes that belong to no project.
