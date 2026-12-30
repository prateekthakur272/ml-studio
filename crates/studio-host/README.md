# studio-host

ML Studio's application layer without a window. Everything a UI can ask for is a plain async function
`fn(app: &App, ...) -> Result<T, AppError>`: projects, files and the editor tools, notebooks, runs, workflows, the
model registry, datasets, model viewing, the playground, and the sandbox's access rules (`access.rs`, `manifest.rs`,
`mounts.rs`). The rules live here once.

Two embedders wrap it and hold no rule of their own:

- `desktop-experimental/src-tauri`: two Tauri commands that pass a name and JSON to `api::call` (`call.rs`), plus what only a window can do
  (`window.rs`: opening a project window, `Platform` for events and the bundled-files folder).
- `crates/studio-bridge`: a C interface for the Flutter app.

**`api::call(app, name, args, sink)` is the interface.** Any command by name, JSON in, JSON out, `AppError` on failure.
An embedder gives the host a `Platform` (`emit` events, `resource_dir`) and, for streaming commands, a `Channel<T>`
per call. `App::start(data_dir, platform)` opens the app's folder, deals with what the last run left behind and starts the
supervisor and the worker pool; `App::shutdown` stops them.

`deps` re-exports the crates the commands' types come from, so a wrapper needs only this crate.

## Tasks

```
cargo test                  # 106 tests; the real-runtime ones are ignored (see their doc comments for env vars)
cargo test -- --include-ignored
```
