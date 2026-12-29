# Phase 1: foundation (done)

Built beside the current app, in `desktop-experimental` and `packages/shared-types`. Nothing in `desktop-experimental/`,
`binder/` or `runtime/` was changed.

## What exists

- **Tauri 2 host** (`src-tauri/src`): starts, opens `studio.db` in the app data folder (identifier
  `io.github.prateekthakur272.mlstudio.next`, so it never shares a folder with the Flutter app), logs
  JSON with `tracing`, stops with a message if the database cannot be opened or upgraded.
- **`studio-core` crate** (no web view, fully testable): `Db` (SQLx, SQLite WAL, numbered migrations),
  `Projects` (create / open / list recent / rename / remove from list, path and name validation),
  `Settings` (typed, validated, tolerant of old data), `Workspaces` (per-project layout JSON,
  size-limited and validated), one `AppError` with stable codes.
- **Typed IPC:** 10 commands (`list_projects`, `create_project`, `open_project`, `rename_project`,
  `remove_project`, `open_project_window`, `get_settings`, `update_settings`, `load_workspace`,
  `save_workspace`) and two events (`projects://changed`, `settings://changed`). TypeScript types are
  generated from the Rust structs into `packages/shared-types/src/generated` (`cargo test -p
  studio-core`).
- **Windows:** a launcher window and one window per project (asking again focuses it).
- **React UI:** launcher (recent projects, new project with folder picker, open folder, rename, remove
  from list), settings dialog (theme, font sizes), workbench shell (activity bar, resizable
  explorer/editor/bottom panels, status bar) whose layout is saved per project. Panels that belong to
  later phases say so ("Not implemented yet (planned for phase N)").
- Capabilities allow only our commands, events, window title and the folder dialog.

## Tests run

- `cargo test -p studio-core`: 16 passed (projects, validation, recent order, settings, workspace,
  restart persistence, type export).
- `pnpm test` (vitest): 15 passed (IPC error mapping, layout parsing, stores, launcher flows).
- `pnpm typecheck`, `pnpm build:web`, `cargo build`, `cargo clippy` / `fmt`; the debug binary was
  started and wrote its database.

## Known limits

- Not run: the full UI end to end in the real web view (no automated desktop UI test yet), release
  bundling, Windows and Linux.
- No file explorer, editor, terminal or Python features yet (phases 2 to 4).
- "Reopen windows" is stored but not acted on yet.
- Icons are a placeholder colour square.

## Next: phase 2 (process supervisor)

`crates/supervisor` with the registry, state machine and spawn/cancel/process-tree logic, tested
before any UI: see `process-supervisor.md`.
