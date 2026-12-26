# Runtime services

**Status: proposed.** A service is a process that implements one interface. It
is thin: IPC, concurrency and lifecycle. The ML work stays in the engine
(`runtime/adapters/`), which does not change.

Related: [system](system.md) · [binder](binder.md) · [IPC](ipc.md) ·
[formats](formats.md) · [playground](playground.md)

## Catalog

| Service | Interface | Uses from the engine | Holds |
|---------|-----------|----------------------|-------|
| inspector | `InspectorService` | `adapters/registry.py`: detect, inspect, convert, tensor slice and stats | nothing between calls beyond small caches |
| inference | `InferenceService` | `registry.runner_for`: describe, run; `onnx_runtime/`, `tflite_format/` | one model's session |
| camera | `CameraService` | the capture half of `onnx_runtime/camera.py` | the camera device |
| tasks | `TaskService` | `worker/tasks.py` | task state in memory |

## Every service

`bin/mlstudio-service --role <name>` (the runtime's own launcher) starts a gRPC server on the address the binder
gives it, using the same handshake, token interceptor and stdin watch as
`runtime/services/server.py` today, then prints the ready line. It also implements
`ServiceControl`:

| Method | Returns |
|--------|---------|
| `Describe` | interface names and versions, service version |
| `Health` | ready flag, resident memory, active calls |
| `Shutdown` | stops after current calls (stdin closing does the same) |

`bin/mlstudio-service --describe` prints the capabilities of all roles as JSON and
exits. It reads package metadata only.

Rules:

- Import ML libraries lazily, inside the call that needs them.
- Map errors as `_abort` and `_adapt` do now: `AdapterError` codes, never
  exception text for unexpected failures.
- Honour cancellation (`context.is_active`, `add_callback`).
- Never log tensor values, image bytes or tokens.

## inspector

One process for all formats. Read-only; it never runs a model. Calls may run in
parallel (8). Its parsers are written for untrusted files (bounds in
[formats.md](formats.md)). If it crashes, open graphs already in the UI remain
and the next call starts a new one.

## inference

One process per model file (canonical path).

- Loads on the first call. A changed file (size or modification time) reloads,
  as the session cache does now.
- Runs are serialised per session. Other calls wait.
- The in-process cache shrinks to what one model needs (one session per
  execution provider). The binder's limit of 3 replaces today's limit of 2
  sessions in one process.
- The TFLite trial run in a child process (decision D-029) is removed: the model
  process is now the thing that may safely crash.
- `StreamCamera` calls `CameraService.Capture` through the binder, keeps only the
  newest frame, runs it and returns the preview and predictions. The engine's
  `stream_camera` takes a frame source instead of opening a device.

## camera

The only process that touches camera hardware.

- `ListCameras` probes devices as today, with timeouts.
- `Capture` streams raw BGR frames, longest side at most `max_side` (default
  1280), at most `max_fps` (default 10, never above 30). Latest frame wins; no
  queue.
- One capture per device; a second gets `DEVICE_UNAVAILABLE`.
- The device is released when the stream ends for any reason. The process stops
  after one idle minute.
- Frames are never written to disk.

A 1280×720 frame is about 2.8 MB, so 10 per second is about 28 MB/s across two
local hops. That is the reason for the `max_side` default; measure before
raising it. macOS asks for camera permission on behalf of the app
(`NSCameraUsageDescription` is already in `Info.plist`); that this still works
two processes below the app must be checked by hand.

## tasks

Long-running work with progress and cancellation; today only the self-test. If
the process dies, `TasksController` marks its unfinished tasks `interrupted`,
which it already does for a lost worker.

## Adding a service

1. Add `contracts/proto/mlstudio/runtime/v1/<name>.proto` with one service.
2. Add `runtime/services/<name>.py` with its servicer, and the role to the
   launcher.
3. Add an entry to `runtime/services.toml`. Choose `singleton` unless work on one
   key must not take down work on another.
4. In the UI, add a typed method group to its SDK, if the UI uses the service.

No binder change is needed.

## Adding a model format

Unchanged: a new adapter package and an entry in `adapters/registry.py`
([formats.md](formats.md)). It is served by `inspector`, and by `inference` if it
sets `supports_inference`.
