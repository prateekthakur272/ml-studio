# Architecture

| Document | Content | Describes |
|----------|---------|-----------|
| [components.md](components.md) | Independent components, contracts, packaging | target design (proposed) |
| [system.md](system.md) | Components, process model, key flows | target design (proposed) |
| [binder.md](binder.md) | Manifest, routing, supervision, permissions | target design (proposed) |
| [services.md](services.md) | Service catalog, how to add one | target design (proposed) |
| [ipc.md](ipc.md) | Interfaces and the mapping from today's protocol | target design (proposed) |
| [migration.md](migration.md) | Steps, acceptance checks, risks | plan, not started |
| [formats.md](formats.md) | Model format adapters | current |
| [playground.md](playground.md) | Running models | current |

The rest of this page describes what is built **today**.

## Today

```text
apps/desktop      Flutter UI, controllers, SQLite repositories
packages/domain   Entities, task state machine, error envelope, repository interfaces
packages/ipc_client  Worker process manager and typed gRPC client
runtime/          Python worker (gRPC server, tasks, capabilities)
proto/            IPC contract, mlstudio.runtime.v1
native/           C++ core behind a versioned C ABI (not yet used by Dart)
```

## Worker lifecycle

1. The app creates a random token and, on macOS and Linux, a private socket folder.
2. It starts `python -I run_worker.py` with an argument array and a reduced environment.
3. The worker prints one `ready` line, then the app checks protocol version and capabilities.
4. Stop: the app closes stdin; the worker cancels tasks and exits, or is killed after 5 s.
5. If the app dies, stdin closes and the worker exits.
6. If the worker dies, its tasks become `interrupted` and it can be restarted from Settings.

## What the worker can access

The worker is a normal process with the user's permissions. It is isolated from
UI crashes but **is not sandboxed**.

## Settings, state and persistence

`Preferences` (`core/storage/preferences.dart`) owns `settings.json` and
`state.json`. Files carry a schema version; invalid or out-of-range values fall
back to defaults per field; a file that cannot be parsed is moved aside as
`*.corrupt` and logged. Window frame restore and save are macOS-only for now
(native `NSWindow` channel, `app/window_persistence.dart`); the frame is
validated against the connected screens before it is applied.

## Updates and network use

The only network traffic the application starts itself is the update check
(`core/updates/update_checker.dart`): a request to
`github.com/<owner>/ml-studio/releases/latest`, falling back to the GitHub REST
API. It runs once at launch (toggle in Settings), or when the user asks. It
sends only the `User-Agent` `ML Studio/<version>`. Nothing is downloaded or
installed; the dialog opens the releases page. Updates require GitHub Releases
tagged `vMAJOR.MINOR.PATCH`.

## Commands, menus and palette

`app/commands/` holds one table of commands (`app_command.dart`), a host that
maps command ids to handlers (`command_host.dart`), the menu layout
(`menu_model.dart`), the native macOS bar, the in-window bar and shortcut
bindings for Windows/Linux, and the palette (`Cmd/Ctrl+K`). A command with no
handler is disabled in menus and absent from the palette.

## Formats and the playground

`runtime/adapters/registry.py` chooses a format adapter; `runtime/adapters/
onnx_runtime/` runs ONNX models and `tflite_format/` runs TFLite. The app side
is `features/models/` (graph viewer and tensor browser) and
`features/playground/`. Contracts: `formats.md` and `playground.md`.

## Known limitations

- PyTorch, SafeTensors, GGUF and NumPy files cannot be run, only browsed.
  TorchScript graphs are not shown.
- A hostile or unusual `.tflite` model can still crash the worker (the UI
  survives and the worker can be restarted).
- Playground tasks without built-in decoding: object-detection boxes,
  segmentation masks and text generation show raw output tensors only.
- Camera capture, CoreML execution and real third-party GGUF/TFLite files have
  not been verified; GGUF dequantisation is checked only against hand-built
  data.
- Parsing an ONNX file cannot be cancelled and loads the whole file into the worker's memory.
- Upstream/downstream highlighting and parameter counts are not implemented.
- Open graphs are not remembered when the project is reopened.
- The graph canvas is not screen-reader accessible.
- Local functions in ONNX models are shown as nodes but not expanded.
- `integration_test/import_model_test.dart` needs an unlocked screen
  (`flutter test integration_test -d macos`). Only its project-creation and import
  steps have been seen to pass; the graph steps are unverified.
- Verified on macOS only. Linux and Windows are untested.
- Worker health is checked at startup; a worker that hangs without exiting is
  not detected during a task.
- A database write failure during a task is logged but not shown in the UI.
- Panel sizes and open tabs are not saved between sessions (APP-005, P1).
- Python environment selection is by environment variable only.
- No diagnostic bundle export yet.
- Menus, shortcuts and the in-window bar are verified by widget tests only;
  the native macOS menu bar and window-frame restore have not been exercised by
  hand on a real window.
- The app icon is built for macOS (asset catalog) and Windows (`app_icon.ico`);
  Linux loads `assets/icon/app_icon.png` as the window icon at start-up. Only the
  macOS bundle has been built and inspected; Windows and Linux are unverified.
  Regenerate all icons with `uv run --with pillow --with numpy python scripts/generate_icon.py`.
