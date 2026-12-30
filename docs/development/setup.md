# Developer setup

## Versions

| Tool | Version | Pinned by |
|------|---------|-----------|
| Rust (stable) | current stable | `rust-version` is not pinned; CI uses stable |
| Node and pnpm | Node 24, pnpm | `desktop-experimental/package.json`, `packages/shared-types/package.json` |
| Python | 3.12 (only 3.12 tested) | `runtime/pyproject.toml` |
| uv | current | used for every Python environment (the app's and each project's) |
| Flutter / Dart | stable / 3.14 | `desktop-stable/pubspec.yaml`, CI (only for the Flutter app) |

Verified on macOS (arm64). Linux and Windows build in CI but have not been run by hand; the sandbox is real on
macOS (`sandbox-exec`), written but not run on Linux (bubblewrap), and absent on Windows.

## Commands

Each project is built alone; `scripts/dev.py` at the root runs them (`python3.12 scripts/dev.py <command> [project...]`):

| Command | What it does |
|---------|--------------|
| `setup` | `cargo fetch` per crate, `pnpm install` for the UI projects, `runtime/.venv` for the runtime |
| `gen` | regenerates the TypeScript types in `packages/shared-types` (the Rust tests write them) |
| `format`, `lint` | `cargo fmt`, `cargo clippy -D warnings`, `pnpm typecheck`, `ruff` |
| `test` | `cargo test` (the real-runtime tests are `#[ignore]`), `vitest`, `pytest` |
| `build` | `cargo build`, the frontend build |
| `run` | the Tauri app with hot reload, told where `runtime/` and its Python are |

Projects, in dependency order: `runtime`, `crates/supervisor`, `crates/studio-core`, `integrations/runtime-manager`,
`crates/workers`, `crates/files`, `crates/monitor`, `crates/workflows`, `crates/registry`, `crates/projectfile`,
`crates/sandbox`, `integrations/git`, `integrations/devtools`, `packages/shared-types`, `crates/studio-host`,
`crates/studio-bridge`, `desktop-experimental`. `python3.12 scripts/check_boundaries.py` fails when a project reaches into one it
does not declare.

The Flutter app has its own script: `python3 desktop-stable/scripts/dev.py setup | format | lint | test | build | run
| release`. `run` builds `crates/studio-bridge` and starts the app against the repository's runtime.

Generated TypeScript (`packages/shared-types/src/generated`) is written by tests; do not edit it by hand.

## How the apps reach the runtime

Neither UI starts Python. The Rust host (`crates/studio-host`) does, inside the app's process, and speaks gRPC to each
service over a private socket.

- The host finds the app's Python at `ML_STUDIO_PYTHON`, then `resources/python`, then (debug builds) `runtime/.venv`.
- It finds the runtime's code at `ML_STUDIO_RUNTIME`, then `resources/runtime`, then (debug builds) `runtime/`.
- The Flutter app loads the host as a library: `ML_STUDIO_BRIDGE`, then beside the app, then (debug builds)
  `crates/studio-bridge/target/{release,debug}/`. Build it first (`cargo build` in `crates/studio-bridge`) or use
  `desktop-stable/scripts/dev.py run`.

Nothing is installed or changed globally.

## Tests that use the real runtime

Ignored by default. They need the scratch environments and sample files named in each test's doc comment, for example
`ML_STUDIO_TEST_PYTHON`, `ML_STUDIO_TEST_RUNTIME`, `ML_STUDIO_TEST_MODEL` (`cargo test -- --include-ignored` in
`crates/studio-host`). The Flutter backends have their own (`desktop-stable/test/host_backends_test.dart`, set
`ML_STUDIO_BRIDGE`, `ML_STUDIO_PYTHON`, `ML_STUDIO_RUNTIME`; `ML_STUDIO_TEST_ENV=1` and `ML_STUDIO_TEST_TRAIN=1` add the
slower ones that build a project environment with uv).

## Release build

Not done end to end. The Flutter bundling steps (macOS Xcode phase, Linux and Windows CMake) expect `bundle/` with
`libmlstudio_bridge`, `service/` (the runtime as a native executable), `runtime/` and `uv/`, which
`scripts/mlstudio_pack.py build` makes (see `docs/rewrite/packaging.md`). A full release build has not been made since the move to
the shared host and the native runtime (D-093).
