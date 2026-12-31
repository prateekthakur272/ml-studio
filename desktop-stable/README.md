# desktop-stable: the ML Studio app

The Flutter desktop app.

- `packages/ipc_client` is the only place that talks to the core. `HostClient` loads the host library
  (`../crates/studio-bridge`, built as `libmlstudio_bridge`) with `dart:ffi` and calls `../crates/studio-host` by command
  name. `RuntimeClient` and `WorkerManager` keep the names the screens use but call the host.
- The host runs inside this app's process. It starts the Python services, in each project's sandbox, and decides what a
  project may read.
- `packages/domain` holds plain types; `packages/graph_view` draws model graphs.

Commands: `python3 scripts/dev.py setup | format | lint | test | build | run | release` (`run` builds the host library
first). Real-runtime tests: `test/host_backends_test.dart`. See [contributing](../docs/contributing.md) and
[project structure](../docs/project-structure.md).
