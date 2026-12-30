# IPC

## UI ↔ host (one interface for every UI)

Every command a UI can ask for is a function in `crates/studio-host` and is reached by name through
`studio_host::api::call(app, name, args, sink)`: arguments are a JSON object with camelCase keys, the answer is JSON,
a failure is an `AppError`, and a stream (terminal, kernel output, language server, camera, chat) goes to the `sink`.
A new command is one function plus one arm in `api.rs`; nothing else changes.

- **Tauri:** the page calls `host_call(command, args)` and, for commands that stream, `host_stream(command, args,
  channel)` (`desktop-experimental/src-tauri/src/call.rs`). `desktop-experimental/src/ipc.ts` is the typed wrapper; only opening another window is
  a Tauri command of its own.
- **Flutter:** `crates/studio-bridge` is a C library (`mls_start`, `mls_call`, `mls_close_channel`, `mls_free_message`,
  `mls_shutdown`) that runs the host in the app's own process; one callback delivers `reply`, `channel` and `event`
  messages as JSON. `HostClient` in `packages/ipc_client` is the Dart side (`call`, `openChannel`, `events`).
- **The runtime's own answers** (a model signature, an inference result, tensors, the graph, cameras, chat) are passed
  through as text by `studio_host::runtime_api`, for UIs that parse them with their own models.

The sections below describe the Tauri page's use of the same commands and the host ↔ Python protocol.

## React ↔ Rust

- **Commands** (functions in `studio-host`, reached through `host_call`) for requests; every command takes and returns Serde structs
  whose TypeScript types are generated (`ts-rs`/`specta`) into `packages/shared-types`. No `any`.
- **Events** for notifications, one topic per concern: `process://<id>/output`, `job://<id>/status`,
  `metrics://<run>`, `monitor://tick`, `workspace://changed`. High-frequency topics are **batched in
  Rust** (≤ 30 messages/s, coalesced) and large payloads are never sent as events.
- **Channels** (Tauri `Channel<T>`) for ordered streams the UI owns (terminal bytes, notebook cell
  output, task events). Closing a channel never stops the process behind it (jobs outlive tabs).
- Every command validates its input (paths canonicalised inside an allowed root, ids parsed, sizes
  capped) and returns `Result<T, AppError>`; `AppError` carries a stable `code`, a user message and
  optional details, the same error codes as `contracts/` today.
- No generic "run this command" command exists. The UI asks for typed operations
  (`start_job{kind, project, config}`), and Rust builds the argument array.

## Rust ↔ Python workers

Phase 2–5 reuse the current **gRPC** contracts (`contracts/proto/mlstudio/runtime/v1`) with `tonic`:
inspector, inference, datasets, tasks, camera (kernels are the host's own, over ZeroMQ, in `integrations/jupyter`). Transport: Unix domain socket in a private
directory (named pipe or token-guarded loopback on Windows). Auth: a random token per process,
passed in the environment and checked in metadata, as now. Routing and per-(service, project)
pools moved from Go to `crates/workers` (D-043; D-050 was superseded by D-058).

For new control channels (health, shutdown, capability negotiation of a future worker) versioned
JSON-RPC 2.0 over the same transport is allowed; both coexist, selected per worker by its manifest.

**Large data never goes through JSON or events.** Tables and tensors are exchanged as Arrow IPC
files or memory-mapped files under the project's `.mlstudio/tmp/`, with the path in the message;
previews are paginated (`offset`, `limit` ≤ 5 000 rows).

## Compatibility

Proto packages are versioned and change additively. A worker reports its protocol version at start;
the host refuses a mismatch with a message naming the worker (as the Go binder does).
