# desktop-stable: the Flutter app

The original ML Studio UI, restored from git history (commit `f9669f5`) and reconnected to the same Rust core as the
Tauri app. Its screens, project list (a JSON file) and domain model are its own.

- `packages/ipc_client` is the only place that talks to the core. `HostClient` loads the host library
  (`../crates/studio-bridge`, built as `libmlstudio_bridge`) with `dart:ffi` and calls `../crates/studio-host` by command
  name. `RuntimeClient` and `WorkerManager` keep the names the screens use but call the host; there is no server, no
  generated gRPC code and no process to start.
- The host runs inside this app's process. It starts the Python services, in each project's sandbox, and decides what a
  project may read; the app records the person's choices (a dataset or model they picked) with it.
- Notebooks, Python packages, datasets, training, evaluation, models (graph, tensors), the playground, camera and chat
  all go through the host. See `../docs/rewrite/phase-10.md` for what was tested and what was not.
- Not here: the Tauri app's workflows, registry, debugger, git and terminals; a permission dialog; package search.

Commands: `python3 scripts/dev.py setup | format | lint | test | build | run | release` (`run` builds the host library
first). Real-runtime tests: `test/host_backends_test.dart` (see `../docs/development/setup.md`).
