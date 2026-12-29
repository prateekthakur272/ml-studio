# runtime: the execution plane

Python workers (inspector, inference, datasets, notebooks, training, evaluation) and the scripts they run.
They run on **each project's own Python environment**, never on one of the app's.

- `adapters/` model formats and inference engines, `services/` the gRPC services, `scripts/` the work that
  runs inside a project (training, conversion, sandboxed loading), `tests/`, `fixtures/`.
- Depends only on `contracts/`. Builds and tests alone: `python3 scripts/dev.py setup | test | lint runtime`.
- Knows nothing about the UI, Tauri or the Rust crates.
