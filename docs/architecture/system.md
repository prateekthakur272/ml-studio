# System architecture

**Status: proposed (target design).** Today's build is described in
[overview.md](overview.md#today). The path from one to the other is in
[migration.md](migration.md). Nothing here is implemented yet.

Related: [components](components.md) · [binder](binder.md) · [services](services.md) · [IPC](ipc.md)

## Goals

- **Three independent components** with one job each: the UI shows things, the
  binder connects things, the runtime does ML work. They are separate in code
  and at run time, share only contracts, and are packaged together
  ([components.md](components.md)).
- **Fault isolation.** A crash while running one model does not stop inspection,
  other models or the UI.
- **A UI that knows interfaces, not processes.** Where a service runs, how many
  copies exist and when they start is the binder's business.
- **Extensible by declaration.** A new service is a manifest entry plus code in
  the runtime. The binder does not change.

## Non-goals (not blocked by this design)

A background daemon shared by other clients, remote execution, third-party
plugin services, shared-memory transfer, OS sandboxing.

## Layers

| Layer | Android analogue | Location | Knows about | Must not |
|-------|------------------|----------|-------------|----------|
| UI | App | `ui/` | screens, state | spawn or address services |
| Runtime SDK (part of the UI) | framework `*Manager` classes | `ui/packages/ipc_client` | interfaces | know the process layout |
| Binder | Binder, ServiceManager, system_server | `binder/` (Go) | services, processes, permissions | contain ML code or decode payloads |
| Services | system services | `runtime/services/` | one interface each | talk to each other directly |
| Engine (part of the runtime) | HAL and native libraries | `runtime/adapters/` | formats and ML runtimes | know about IPC |

The analogy is structural. Android's binder is a kernel driver that copies
transactions between processes; ours is a user-space gRPC router. It gives
discovery, lifecycle and permissions, not kernel-enforced isolation.

## Process model

```mermaid
flowchart LR
  subgraph app[Flutter app process]
    UI[UI] --> SDK[Runtime SDK]
  end
  subgraph binder[Binder process · Go]
    REG[Registry] --- ROUTE[Router] --- SUP[Supervisor] --- PERM[Permissions]
  end
  SDK -- "gRPC over local socket" --> ROUTE
  ROUTE --> INSP[inspector · 1]
  ROUTE --> TASK[tasks · 1]
  ROUTE --> CAM[camera · 1, on demand]
  ROUTE --> INF1[inference · model A]
  ROUTE --> INF2[inference · model B]
  INF1 -. "camera.Capture, via binder" .-> ROUTE
```

| Process | Count | Started | Stopped |
|---------|-------|---------|---------|
| binder | 1 | with the app | with the app |
| inspector | 1 | first inspection call | app exit |
| tasks | 1 | first task | app exit |
| camera | 1 | first camera call | 1 minute idle, or app exit |
| inference | 1 per open model, at most 3 | first call for that model | 10 minutes idle, eviction, or app exit |

Every process is a child of the binder, and the binder is a child of the app.
Each watches its standard input: when the parent closes it, or dies, the child
exits. No process outlives the app.

## Repository layout (target)

```text
contracts/          the only thing shared
  proto/mlstudio/   binder/v1 and runtime/v1
  schemas/          model IR, playground and tensor JSON
ui/                 Flutter app
  app/              (today apps/desktop)
  packages/         ipc_client (Runtime SDK), domain, graph_view
binder/             Go module: cmd/mlstudio-binder, internal/{config,registry,router,supervisor,auth}
runtime/            Python project
  services.toml     service manifest
  bin/              mlstudio-service launcher
  services/         one servicer per role
  adapters/         engine: format adapters and ML runtimes
  tests/            its own tests and fixtures
packaging/          assembles the three built artifacts
tests/system/       black-box tests of the packaged product
```

`runtime/worker/` is dissolved: `server.py` splits into `services/`, while
`tasks.py`, `log.py` and `capabilities.py` move beside the services that use
them.

## Key flows

### Cold start

```mermaid
sequenceDiagram
  participant App
  participant Binder
  participant Probe as mlstudio-service --describe
  App->>Binder: spawn (token in env)
  Binder->>Binder: load services.toml
  Binder->>Probe: run once
  Probe-->>Binder: capabilities as JSON, then exit
  Binder-->>App: ready line on stdout
  App->>Binder: ServiceManager.GetHealth and GetCapabilities
```

No service starts until it is needed. The probe reads package metadata only, so
it imports no ML library.

### First run of a model

```mermaid
sequenceDiagram
  participant UI
  participant Binder
  participant Inf as inference(model A)
  UI->>Binder: RunInference(path = A, ...)
  Binder->>Binder: no instance for A, check the limit of 3
  Binder->>Inf: spawn, wait for the ready line
  Binder->>Inf: ServiceControl.Describe (version check)
  Binder->>Inf: forward the request bytes
  Inf-->>Binder: response or coded error
  Binder-->>UI: the same, unchanged
```

### A model process crashes

```mermaid
sequenceDiagram
  participant UI
  participant Binder
  participant A as inference(A)
  participant B as inference(B)
  UI->>Binder: RunInference(A)
  Binder->>A: forward
  A--xBinder: process exits
  Binder-->>UI: WORKER_DISCONNECTED, "the process running A stopped"
  UI->>Binder: RunInference(B)
  Binder->>B: forward, unaffected
  UI->>Binder: RunInference(A) again
  Binder->>Binder: restart A (with backoff)
```

### Live camera

```mermaid
sequenceDiagram
  participant UI
  participant Binder
  participant Inf as inference(A)
  participant Cam as camera
  UI->>Binder: StreamCamera(path = A, camera 0)
  Binder->>Inf: forward
  Inf->>Binder: CameraService.Capture(0), with the service's own token
  Binder->>Binder: permission check
  Binder->>Cam: forward
  loop newest frame only
    Cam-->>Inf: raw frame (through the binder)
    Inf-->>UI: preview JPEG and predictions (through the binder)
  end
  UI->>Binder: cancel
  Binder->>Inf: cancel
  Inf->>Binder: cancel Capture
  Cam->>Cam: release the device
```

### App exit

The app closes the binder's standard input. The binder stops accepting calls,
cancels streams, closes each service's standard input, waits up to 5 seconds and
kills what is left.

## Costs

- Each model process carries its own Python interpreter and ML runtime, roughly
  100 to 300 MB (an estimate, to be measured in step 3 of the migration), and
  adds a sub-second start on first use.
- A third toolchain (Go) and one more binary to package.
- Every payload crosses one extra local hop; camera frames cross two. That is
  adequate at 10 frames per second and not meant for high-resolution video.
- Windows uses loopback TCP, since `grpcio` has no Unix sockets there. Only
  macOS can currently be verified.
