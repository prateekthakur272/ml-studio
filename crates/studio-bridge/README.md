# studio-bridge

The C interface to `studio-host`, built as a dynamic library (`libmlstudio_bridge`) for the Flutter app, which loads
it with `dart:ffi` (`desktop-stable/packages/ipc_client/lib/src/host_client.dart`). The host runs inside the app's
process on its own Tokio runtime; there is no server and no proxy.

## Interface

| Function | |
| --- | --- |
| `mls_start(data_dir, resources, callback, user)` | Starts the host; returns a handle, or null (see `mls_last_error`) |
| `mls_call(host, id, command, args_json)` | Runs a command by name; returns at once; the answer comes through the callback |
| `mls_close_channel(host, id)` | The UI is done with call `id`'s stream |
| `mls_free_message(ptr)` | Gives a callback message back |
| `mls_shutdown(host)` | Stops what the host started and frees it |

One callback receives everything as JSON: `{"t":"reply","id","ok"|"error"}`, `{"t":"channel","id","item"}` (terminal
output, kernel output, language-server messages), `{"t":"event","name","payload"}`. Arguments are a JSON object with
camelCase keys, as the TypeScript UI sends them; errors are the host's `AppError`.

The commands are `studio_host::api`'s, the same ones the Tauri page calls; this crate adds nothing to them. A new
command is added once, in `studio-host`.

## Tasks

```
cargo build            # target/debug/libmlstudio_bridge.dylib (.so, .dll)
cargo test             # through the C functions, with a real host and a real terminal
```
