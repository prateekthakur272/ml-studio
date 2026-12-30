# runtime: the execution plane

Python workers (inspector, inference, datasets, notebooks, training, evaluation) and the scripts they run.
Looking at things (inspection, tables, datasets, the playground) runs on **the app's Python**. What produces a
recorded result (training, evaluation, conversion, loading) and notebook kernels run on **the project's own Python**
(D-074).

- `adapters/` model formats and inference engines, `services/` the gRPC services, `scripts/` the work that
  runs inside a project (training, conversion, sandboxed loading), `tests/`, `fixtures/`.
- Depends only on `contracts/`. Builds and tests alone: `python3 scripts/dev.py setup | test | lint runtime`.
- Knows nothing about the UI, Tauri or the Rust crates.
