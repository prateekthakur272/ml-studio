# Binder

**Status: partly built** (steps 2 and 3 of the [migration](migration.md): proxy,
manifest with `singleton` and `per_key` services, supervision, eviction and idle
stopping; no permissions or `ServiceManager` of its own yet). The binder is the only address the UI knows. It is a Go
program in `binder/` with four parts: registry, router, supervisor, permissions.
It contains **no ML code** and does not interpret payloads.

Related: [system](system.md) · [services](services.md) · [IPC](ipc.md)

## Startup and configuration

The app launches it the way it launches the Python worker today
(`desktop/packages/ipc_client/lib/src/worker_manager.dart`):

```text
mlstudio-binder [--services <path to services.toml>] (--socket <path> | --tcp)
env: MLSTUDIO_TOKEN=<random, per launch>
stdout: one line {"event":"ready","protocol_version":2,"port":N}
stdin: closing it asks the binder to shut down
```

The binder knows nothing about Python or any runtime's layout. Without
`--services` it uses `ML_STUDIO_SERVICES`, otherwise the manifest in the runtime
folder beside it.

The UI finds only the binder: `ML_STUDIO_BINDER`; otherwise in debug builds the
developer build of the binder; in release builds, beside the app executable.
Release builds never search parent folders.

## Service manifest

Owned and shipped by the runtime (`runtime/services.toml`), read once at startup.

```toml
manifest_version = 1
describe = ["bin/mlstudio-service", "--describe"]   # capabilities, run once

[services.inspector]
interfaces = ["mlstudio.runtime.v1.InspectorService"]
command    = ["bin/mlstudio-service", "--role", "inspector"]
instances  = "singleton"
max_concurrent_calls = 8

[services.tasks]
interfaces = ["mlstudio.runtime.v1.TaskService"]
command    = ["bin/mlstudio-service", "--role", "tasks"]
instances  = "singleton"

[services.camera]
interfaces = ["mlstudio.runtime.v1.CameraService"]
command    = ["bin/mlstudio-service", "--role", "camera"]
instances  = "singleton"
idle_timeout = "1m"

[services.inference]
interfaces = ["mlstudio.runtime.v1.InferenceService"]
command    = ["bin/mlstudio-service", "--role", "inference"]
instances  = "per_key"
key_field  = 2            # `path` in every InferenceService request
key_kind   = "file_path"  # canonicalised before comparison
max_instances = 3
idle_timeout  = "10m"
may_call = ["mlstudio.runtime.v1.CameraService/Capture"]
```

| Field | Meaning | Default |
|-------|---------|---------|
| `interfaces` | gRPC services this process implements. Each interface belongs to exactly one entry. | required |
| `command` | Executable (relative to the manifest's folder) and its arguments. No shell. Any language. | required |
| `instances` | `singleton` or `per_key` | required |
| `key_field` | Protobuf field number of the instance key (a string) in every request; the key is used as given. `key_kind` is not built | required for `per_key` |
| `max_instances` | Live processes allowed, `per_key` only | 3 |
| `idle_timeout` | Stop a `per_key` process after this long with no calls | 10m |
| `start_timeout` | Time allowed to print the ready line | 30s |
| `max_concurrent_calls` | Further calls get `RESOURCE_EXHAUSTED` | 16 |
| `may_call` | Methods this service may call through the binder | none |

An invalid manifest (unknown field, duplicate interface, `per_key` without a
key) stops the binder with a clear message. The manifest decides what gets
executed, so it is as trusted as the runtime code beside it: it comes only from
the installed runtime, or from a path the user set explicitly.

## Routing

1. Take the full method name, for example
   `/mlstudio.runtime.v1.InferenceService/RunInference`.
2. Find the manifest entry for the interface. Unknown: `UNIMPLEMENTED`.
3. Check the caller's permission.
4. `singleton`: use the instance. `per_key`: read the first request message,
   take field `key_field` (a string) with `protowire`, canonicalise it (absolute,
   symlinks resolved), and use or create the instance for that key. A missing
   key is `INVALID_REQUEST`.
5. Open the same method on the instance and pipe messages both ways as raw
   bytes. Forward the deadline and cancellation; forward the response headers,
   status and trailers unchanged. Replace the caller's token with the
   instance's.

Implementation: `grpc.UnknownServiceHandler` with a pass-through codec; only
`ServiceManager` is a normally generated service. Messages are limited to
32 MiB, the limit today's worker uses.

## Supervision

```mermaid
stateDiagram-v2
  [*] --> declared
  declared --> starting: first call
  starting --> ready: ready line and version check pass
  starting --> crashed: exit, timeout or mismatch
  ready --> busy: call
  busy --> ready: last call ends
  ready --> stopping: idle, evicted, restart or shutdown
  busy --> crashed: process exits
  ready --> crashed: process exits
  stopping --> declared
  crashed --> declared: next call, after backoff
  crashed --> failed: 3 crashes within 60 s
  failed --> declared: ServiceManager.Restart
```

- Concurrent first calls for one instance share a single start.
- A crash fails only the calls on that instance. Calls are **never retried
  automatically**: a run is not assumed to be safe to repeat.
- Backoff before a restart: 0 s, 1 s, 5 s.
- Eviction: when a new `per_key` instance would exceed `max_instances`, stop the
  least recently used **idle** one. If all are busy, the new call gets
  `RESOURCE_EXHAUSTED` ("Too many models are running").
- Stop: close stdin, wait 5 s, kill. If the binder itself is killed, the pipes
  close and the services exit on their own.

## Permissions and security

- **Three token kinds**, all random and per launch: app to binder
  (`MLSTUDIO_TOKEN`), binder to each instance, and each instance back to the
  binder (`MLSTUDIO_BINDER_TOKEN`, with `MLSTUDIO_BINDER_ADDRESS`). Compared in
  constant time, passed only through the environment.
- The binder identifies a caller by its token. The app may call every interface.
  A service may call only the methods in its `may_call`. Everything else is
  `PERMISSION_DENIED`.
- Sockets live in a directory created private to the user; on Windows, loopback
  TCP only. Nothing listens on a public address.
- Services start with a reduced environment, as the worker does today.
- **Process separation is not a sandbox.** Every service runs with the user's
  own file and device access.

## Errors

The existing envelope stays: a gRPC status plus the `x-mlstudio-error-code`
trailer. The binder adds:

| Situation | gRPC status | Code |
|-----------|-------------|------|
| Instance exited during a call | `UNAVAILABLE` | `WORKER_DISCONNECTED` |
| Instance cannot start, or is `failed` | `UNAVAILABLE` | `WORKER_DISCONNECTED`, with the reason |
| Interface version mismatch | `FAILED_PRECONDITION` | `DEPENDENCY_MISSING` |
| All model slots busy, or too many calls | `RESOURCE_EXHAUSTED` | `RESOURCE_EXHAUSTED` |
| Caller lacks permission | `PERMISSION_DENIED` | `INTERNAL_ERROR` |

Messages name the service and, for models, the file name. They never include
paths beyond that, payloads or stack traces.

## Observability

- One JSON object per line: timestamp, severity, component, service, instance,
  request id, code, message. Same shape as `runtime/services/log.py` writes now.
- The binder reads each service's stderr, tags it with the instance and forwards
  it on its own stderr, so the app's log panel keeps working.
- `ServiceManager.WatchServices` streams state, instance key, process id, start
  count, last error, and resident memory as reported by `ServiceControl.Health`.

## Testing

A fake service binary (Go) that can sleep, stream, crash and refuse to start
exercises routing, key extraction, permissions, the state machine, backoff,
eviction, idle stop and shutdown without Python. No test may leave a process
behind.


## Running on a project's Python (D-050)

A service in `services.toml` may have two commands. `command` is the app-wide
process (the frozen runtime), used for calls that name no project and for the
`manager`. `project_command` is a template, `{python}` being the project's
interpreter (`<project>/.mlstudio/python/.venv`) and `{runtime}` the runtime
folder; the process gets `PYTHONPATH={runtime}` and `ML_STUDIO_PROJECT`.

Routing, in `internal/router/router.go`:

| Call carries | Served by |
|---|---|
| `x-mlstudio-project: <folder>` and the service has `project_command` | one process per (service, project) (and per key for `per_key` services), on that project's Python |
| `x-mlstudio-scope: app` | the app-wide process, even with a project (making the environment) |
| nothing, service has `command` | the app-wide process |
| nothing, service has only `project_command` | refused: `PROJECT_REQUIRED` |
| a project without an interpreter | refused: `PROJECT_ENV_MISSING` |

For singleton services `max_instances` and `idle_timeout` then count projects.
