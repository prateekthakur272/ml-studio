# desktop-experimental: the Tauri app

What people run. `src/` is the React UI (screens, stores, the typed wrapper in `src/ipc.ts`); `src-tauri/` is the thin
window layer.

- The UI talks only to the host, through `src/ipc.ts`, which sends every command by name to `host_call` (or
  `host_stream` for commands that stream). It never starts processes or reads files itself.
- `src-tauri/` holds no business logic and no list of commands: `call.rs` passes a name and JSON to
  `studio_host::api::call`, `window.rs` opens windows and gives the host its `Platform` (events, the bundled folder).
  The commands and their rules are in `../crates/studio-host`, shared with the Flutter app.
- A standard Tauri project (`package.json`, `vite.config.ts`, `src/`, `src-tauri/`) with its own `.gitignore`. It
  depends on `../crates/studio-host` (a Cargo path dependency) and `../packages/shared-types` (`link:`). It never reads
  `runtime/`.
- Commands: `python3 scripts/dev.py setup | gen | format | lint | test | build desktop-experimental`; `pnpm dev` (in this folder)
  runs the app with hot reload.
