# crates: Rust libraries

Logic that must not need a window or a web view, so it is testable on its own.

| Crate | Responsibility |
|---|---|
| `studio-core` | projects, settings, workspace state, the project's records as files (runs, registry, approvals), process records |
| `supervisor` | starting, supervising, signalling and recovering processes; PTYs; bounded output |
| `workers` | the Python services on a project's own interpreter: starting them (private socket, token), per-project and per-model pools, the gRPC client generated from `contracts/` |
| `files` | the editor's view of a project: safe relative paths, list/read/write/rename/delete, quick open, text search, change watching |

Later: `monitor`, `plugins`, language-server bridges (phase 4).
Rules: no crate depends on the host (`src-tauri`) or a UI; types the UI needs get `#[derive(TS)]` and are
exported to `packages/shared-types`. Each crate is its own project: `python3 scripts/dev.py test crates/<name>`.

The crates that drive outside tools (Git, language servers and debuggers, uv and Python interpreters) are in
[`integrations/`](../integrations/README.md).
