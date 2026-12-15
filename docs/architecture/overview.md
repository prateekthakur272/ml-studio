# Architecture (R0)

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

## Known limitations

- Only ONNX can be imported. No SafeTensors or PyTorch support, and no tensor value view yet.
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
