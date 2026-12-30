# ML Studio on Tauri 2 + Rust + React (rewrite plan)

Status: **built** (phases 1 to 10; see `milestones.md` and the `phase-*.md` notes). The stack is Tauri 2, Rust and
React/TypeScript with isolated per-project Python environments. The Flutter UI was restored later and runs on the same
Rust core (`phase-10.md`). No proxy or binder process exists.

| Document | Content |
|---|---|
| `architecture.md` | goals, planes, layers, repository layout, technology list, module map, what is reused |
| `ipc.md` | React↔Rust commands and events, Rust↔Python protocol, large data |
| `process-supervisor.md` | registry, states, spawning, trees, buffering, recovery |
| `python-runtime.md` | interpreter discovery, uv/Conda/venv, worker protocol, project isolation |
| `storage.md` | what the app keeps (project paths, settings), what each project folder keeps, sealed approvals, older data |
| `security.md` | trust model, validation, secrets, plugin permissions, sandboxing |
| `milestones.md` | phases with acceptance checks, migration map from the old code, risks |
| `phase-*.md` | what each phase built, verified and left out; `phase-10.md` is the shared host (`studio-host`, `studio-bridge`) and the Flutter app on it |

## Decisions that differ from the brief, and why

1. **Rust↔Python uses the existing gRPC contracts first** (`contracts/proto`, via `tonic`), not
   JSON-RPC. The Python services behind them (formats, inference, datasets, notebooks, training,
   sandbox: 750 passing tests) already speak it, run on the project's own interpreter, and would
   otherwise be rewritten. JSON-RPC stays an option for new, small control channels (see `ipc.md`).
2. **Rust replaced the Go binder** (supervision, per-project process pools, D-043). A Rust re-creation of it for the
   Flutter app (phase 9) was itself removed in phase 10 (D-066): both UIs call `crates/studio-host` directly.
3. **Notebooks:** the brief says Jupyter Server; the current code drives kernels directly with
   `jupyter_client` inside the notebook service. Phase 5 keeps that unless Jupyter Server is needed
   for compatibility with extensions.

