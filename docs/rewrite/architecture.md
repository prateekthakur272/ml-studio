# Architecture

## Goals and non-goals

Goals: a local-first ML IDE (code, data, experiments, training, evaluation, registry) with a fast
UI, one reliable process supervisor, and a separate Python environment per project.
Non-goals for now: remote execution, cloud API, team collaboration, a Rust-implemented Python
language server (Pyright and Ruff are used).

## Two planes

**Control plane (Rust, in the Tauri host):** application lifecycle, project manager, process
supervisor, Python runtime manager, job scheduler, resource monitor, configuration, event bus,
plugin manager, storage, permissions. The UI never starts or signals a process itself.

**Execution plane (separate processes):** Python workers (inspect, inference, datasets
kernels, training, evaluation), PTY shells, external CLIs (git, uv, conda, docker), later SSH/Docker
workers. A crash in one never takes down the host.

```
React/TS UI ── host_call / host_stream ──▶ desktop-experimental/src-tauri ─┐
Flutter UI ── dart:ffi ──▶ crates/studio-bridge ───────────────┤
                                                               ▼
                                          crates/studio-host (Rust core: the commands and their rules)
                                             ├ ProjectManager   ├ ProcessSupervisor ◀─ every process
                                             ├ RuntimeManager   ├ Scheduler (jobs)
                                             ├ Storage (SQLite) ├ EventBus (tokio broadcast)
                                             └ Monitor (sysinfo/GPU)
                                                  │ gRPC over UDS / loopback+token
                                  ┌───────────────┼───────────────┐
                           inspector worker  inference worker  notebook/training/eval workers
                           (project A .venv)  (project A .venv)  (project B .venv ...)
```

## Layers and rules

| Layer | Lives in | Rule |
|---|---|---|
| UI | `desktop-experimental/src` (React), `desktop-stable/lib` (Flutter) | no process, filesystem or network access except through the host's commands |
| Shared types | `packages/shared-types` | generated from Rust (`ts-rs`/`specta`) so both sides agree |
| Rust core | `crates/studio-host` (the commands and their rules: `api::call`), wrapped by `desktop-experimental/src-tauri` and `crates/studio-bridge`, which hold no rule of their own | owns OS processes, files, database |
| Workers | `python/` (reused from `runtime/`) | run on the **project's** interpreter, never the app's |
| Contracts | `contracts/proto` (shared with the current app) | additive, versioned |

## Repository layout (monorepo of separate projects)

```
ml-studio/
  desktop-experimental/               Tauri app (standard layout): src/ React UI, src-tauri/ thin window layer
  desktop-stable/       Flutter app (packages domain, graph_view, ipc_client); loads the host library by dart:ffi
  crates/                core Rust libraries (no outside tool is driven from here)
    studio-host/           the commands a UI can ask for, and their rules (one interface: api::call)
    studio-bridge/         the C interface to studio-host (cdylib), for the Flutter app
    studio-core/           projects, settings, storage, process records
    supervisor/            the process supervisor
    workers/               the Python services on a project's interpreter: pools and the gRPC client
    files/                 the editor's files: safe paths, search, watching
  integrations/          one Rust project per outside tool ML Studio drives
    runtime-manager/       uv, Conda, interpreters, Ruff
    git/                   the user's git
    devtools/              language servers and debug adapters (framing and links)
  packages/
    shared-types/          TypeScript library, generated from the Rust structs (committed, CI-checked)
  runtime/               Python project: workers on each project's own interpreter
  contracts/             .proto interfaces between the host and the workers
  docs/  scripts/
```

Every project has its own manifest, lock file, `.gitignore` and README; there is no top-level workspace,
and all developer scripts live in `scripts/` (`python3 scripts/dev.py <command> [project]`). Dependencies are
explicit and one-way: `desktop-experimental` → `crates/studio-host`, `packages/shared-types`; `studio-bridge` → `studio-host`; `studio-host` → the other crates, `integrations/*`, `packages/shared-types`; integrations →
`crates/supervisor` (every outside program they start is a supervised process); `crates` never depend on an
integration; `studio-core` → `supervisor`; the Rust projects' tests write the types into `shared-types`;
`runtime` → `contracts` only. No UI reads `runtime/`: the host starts the services as processes and speaks gRPC to them.
`scripts/check_boundaries.py` enforces the declared graph in CI.

## Technology list (and what each is for)

Frontend: React, TypeScript, Vite, Zustand (selector-based, high-frequency metrics kept in
separate stores), Tailwind, Monaco, xterm.js, React Flow, ECharts, TanStack Virtual, a docking
layout (`dockview`), Web Workers for chart downsampling and diffing.
Rust: Tauri 2, Tokio, Serde, SQLx + SQLite, portable-pty, notify, Tantivy (project search),
tracing, sysinfo, tonic/prost (worker protocol), `keyring` (OS credential store), `ts-rs`/`specta`
(types). Windows Job Objects via `windows` crate, Unix process groups via `nix`.
Python (per project, installed by the app): grpcio, protobuf, onnx, onnxruntime;
ipykernel (the kernel itself, driven by the host's `integrations/jupyter`); ML frameworks only when the project adds them.
Tools: uv (envs), Pyright + Ruff (LSP, run as supervised processes on the project env), MLflow
(tracking server per project, started on demand), DuckDB/Polars/Arrow in the dataset worker.

## Module responsibility map

| Module | Rust owner | Python worker | UI feature |
|---|---|---|---|
| Workbench, projects | `projects`, `storage` | – | `features/projects` |
| Editor + LSP | `lsp` (spawns Pyright/Ruff on the project env), `indexing` | – | `features/editor` |
| Terminal | `terminal` (PTY), supervisor | – | `features/terminal` |
| Debugging | `debug` (DAP bridge to debugpy) | debugpy in project env | editor + debug panel |
| Notebooks | supervisor, `integrations/jupyter` | the project's `ipykernel` | `features/notebooks` |
| Datasets | `datasets` bridge | datasets worker (DuckDB/Polars/Arrow) | `features/datasets` |
| Training / evaluation | `scheduler` | training/eval scripts | `features/training`, `evaluation` |
| Experiments, registry | `experiments` (+MLflow) | – | `features/experiments`, `models` |
| Playground | `inference` bridge | inference worker | `features/playground` |
| Monitor | `monitor` | – | `features/monitoring` |
| Plugins | `plugins` | – | extension points |
