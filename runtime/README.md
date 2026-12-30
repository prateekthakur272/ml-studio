# runtime: the execution plane

The gRPC services (inspector, inference, datasets, tables, camera, tasks) and the scripts they start.
The services ship as **one native executable**, `mlstudio-service --role X` (PyInstaller, `mlstudio_service.spec`, D-093),
and run from source as `python run_service.py --role X`. Looking at things (inspection, tables, datasets, the
playground) is done by them. What produces a recorded result (training, evaluation, conversion, loading) and notebook
kernels run on **the project's own Python** (D-074); the scripts for that are plain files that import `adapters/`, so
`runtime/` is always shipped as source too.

- `adapters/` model formats and inference engines, `services/` the gRPC services, `scripts/` the work that
  runs inside a project (training, conversion, sandboxed loading), `tests/`, `fixtures/`.
- Depends only on `contracts/`. Builds and tests alone: `python3 scripts/dev.py setup | test | lint runtime`.
- Knows nothing about the UI, Tauri or the Rust crates.
