# Milestones and risks

## Phases (each ends with tests run, files listed, known limits written down)

| # | Deliverable | Acceptance |
|---|---|---|
| 1 | Tauri 2 shell, React workbench layout (docking, panels), project manager, SQLx + migrations, typed commands/events (generated types), settings | app starts < 3 s; create/open/recent projects survive restart; `cargo test`, `pnpm test`, type generation checked in CI |
| 2 | **Process supervisor**, PTY terminal, registry in SQLite, cancellation, process trees, bounded output, recovery, resource monitor | the test list in `process-supervisor.md` passes on macOS, Linux, Windows; no orphans after a kill -9 of the host |
| 3 | Runtime manager: discovery/probe, uv + Conda + venv, project interpreter (3a, done); worker pools over gRPC reusing `runtime/` Python (3b, done); Ruff/Pyright moved to phase 4 with the editor they serve | per-(service, project) pools behave like today's binder tests; two projects use two interpreters |
| 4 | 4a (done): Monaco editor, explorer, tabs, quick open, text search, Ruff, read-only Git, file watching. 4b (done): Pyright language server, debugger (debugpy), Git stage/commit and change bars. Not built: split editors, a search index, file compare |
| 5 | Done: notebooks (a kernel per notebook on the project's Python, confined; trust; cells, rich output) and the dataset explorer (DuckDB: CSV, TSV, Parquet, JSON, JSON Lines, Arrow; paged, sortable, filterable, profiled). Not built: Polars, Excel and database tables, dataset comparison, notebook widgets and JavaScript outputs |
| 6 | Done: runs recorded per project (train and evaluate on the project's Python, cancel, resume from checkpoint, metrics per epoch, comparison charts), a resource monitor (CPU, memory, disk, per-process, NVIDIA GPU), and an image playground. Not built: MLflow (own experiment record instead, D-053), detection training, text/camera/chat playground screens, GPU numbers verified on real hardware |
| 7 | Started: **workflow builder done** (saved chains of training and evaluation steps, outputs passed between steps, preflight checks, graph, run and cancel; `phase-7.md`). **Model registry done** (copies with hash, per-name versions, stages with one production, tags, notes, verify; `phase-7b.md`). **Project as YAML done for the manifest and workflows** (`projectspec.yaml`, `workflows/*.yaml`; `phase-7c.md`, `docs/project-file.md`), with an **approval prompt** for manifests that ask for network, folders or a pinned interpreter (`phase-7d.md`). **Two Pythons**: app services on the app's Python, project code on the project's (`phase-7e.md`). **Model viewer and more formats** (full pickled models read statically, `.ckpt`; a viewer for every format) and a cleaner project layout (`.venv`, `runs/`, `registry/`; `.mlstudio` = config only) (`phase-7f.md`). **Every project action in the project's sandbox** (`phase-7g.md`). **Parity gaps closed** (datasets, evaluation results, text and tensor playground, graph view, convert to ONNX, sandboxed pickle load; `phase-8.md`; camera, LLM chat and menus are still missing). Not built: Docker/SSH/remote, plugins, collaboration | per-feature acceptance written when scheduled |
| 10 | **One host for both UIs**: the Tauri host's logic moved to `crates/studio-host` (`api::call` is the single interface); `crates/studio-bridge` exposes it to Flutter over `dart:ffi`; the Flutter app's notebooks, packages, datasets, training, evaluation, models, playground and chat call it; the proxy and the Dart gRPC client are deleted (`phase-10.md`, D-065, D-066). Not verified: real inference/camera/chat runs, release packaging, Linux/Windows | `flutter test`, host, bridge and client tests; four real runs through the Flutter backends |

## Risks

Rewrite size;
Windows/Linux unverifiable on this machine; Monaco/LSP/DAP integration effort; two UIs to keep working on one core; Tauri web view differences per OS (camera, WebGL). Mitigation: keep the
current app shippable, build vertically (Phase 1–3 end to end before breadth), and keep Python and
contracts untouched so risk stays in the new Rust/React layers.
