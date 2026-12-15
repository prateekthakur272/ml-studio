# Implementation plan

Source of truth: `requirements (1).md`. Current milestone: **R0 (Foundation)**.

Status: all tasks below pass on macOS (arm64). Linux and Windows are not yet
verified, and the CI workflow has not run.

## R0 tasks

| # | Task | Depends on | Acceptance check |
|---|------|-----------|------------------|
| R0.1 | Repository, toolchain pins, dev scripts | - | `scripts/dev.py setup` succeeds |
| R0.2 | Application shell (navigation, panels, tabs, task area, themes) | R0.1 | Widget tests; macOS debug build |
| R0.3 | Domain types, repositories, SQLite schema and migrations | R0.1 | Persistence tests, including reopen |
| R0.4 | Protobuf contract, Python worker, process manager, IPC client | R0.1 | Health, auth, cancel, crash and restart tests |
| - | C++ core library with a versioned C ABI | R0.1 | CTest passes |

Section 18's "R0.5 ONNX import" is deferred to R1 (see DECISIONS.md, D-001).

## Risks

| Risk | Mitigation |
|------|------------|
| Only macOS is available locally | CI workflow covers Linux and Windows; unverified until it runs |
| Windows has no Unix sockets in grpcio | Loopback TCP plus per-launch token |
| macOS App Sandbox blocks spawning Python | Sandbox disabled (D-004); revisit before packaging |
| Bundling Python and ML frameworks | Out of scope for R0; documented developer setup only |

## R1 progress

Done: ONNX adapter, model IR, import into projects, graph viewer (pan, zoom,
fit, select, search, subgraphs), node inspector.
Not started: SafeTensors, PyTorch checkpoint metadata.

## Next milestone: R1 (remaining)

ONNX adapter and model IR, graph viewer, SafeTensors metadata and slices,
safe PyTorch checkpoint metadata, artifact import into a project.
