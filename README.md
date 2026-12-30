# ML Studio

Local-first desktop IDE for inspecting machine-learning models.
Specification: [requirements (1).md](requirements%20(1).md).

**Status.** Two desktop apps share one Rust core and one Python runtime:

- **`desktop-experimental/`**: Tauri 2 + React/TypeScript. Projects, files and editor, notebooks, data, runs, workflows, model registry, model viewer, playground, sandbox and permissions.
- **`desktop-stable/`**: the original Flutter UI, restored and reconnected to the same core (notebooks, packages, datasets, training, evaluation, models, playground, chat). It has the Flutter app's own screens and project list.

Both call the same functions in `crates/studio-host`; neither talks to Python itself. How: [docs/rewrite/phase-10.md](docs/rewrite/phase-10.md). The whole rewrite: [docs/rewrite](docs/rewrite/README.md). Decisions: [DECISIONS.md](DECISIONS.md) (latest D-066).

```
React UI ─ host_call ─▶ desktop-experimental/src-tauri ─┐
                                           ├▶ crates/studio-host ─ gRPC over a private socket ─▶ Python services (sandboxed, per project)
Flutter UI ─ dart:ffi ─▶ crates/studio-bridge ┘        (rules, state, permissions)
```

## Layout: separate projects

| Folder | A separate project: | Depends on |
|--------|---------------------|-----------|
| `desktop-experimental/` | the Tauri app: `src/` React UI, `src-tauri/` the thin window layer (pnpm + Cargo) | `crates/studio-host`, `packages/shared-types` |
| `desktop-stable/` | the Flutter app (Dart packages `domain`, `graph_view`, `ipc_client`); loads the host library through `dart:ffi` | `crates/studio-bridge` (built library), `contracts/` |
| `crates/studio-host/` | Rust library: every command a UI can ask for and its rules (projects, files, editor, notebooks, runs, workflows, registry, datasets, access and manifest approval, runtime passthrough). `api::call(app, name, json)` is the one interface | the libraries below |
| `crates/studio-bridge/` | Rust `cdylib`: the C interface to `studio-host` for the Flutter app | `crates/studio-host` |
| `crates/studio-core/` | Rust library: projects, settings, workspace state, records as files in the project's folder, process records | `crates/supervisor` |
| `crates/supervisor/` | Rust library: starting, supervising and recovering processes, PTYs | nothing |
| `crates/workers/`, `crates/files/`, `crates/monitor/`, `crates/workflows/`, `crates/registry/`, `crates/projectfile/`, `crates/sandbox/` | Rust libraries: the Python services of a project (pools, gRPC client); the editor's files; CPU, memory, disk and GPU use; saved workflows; model registry files; the project's `projectspec.yaml`; the sandbox every service of a project runs in | `crates/supervisor` / nothing |
| `packages/shared-types/` | TypeScript library: types generated from the Rust structs | nothing |
| `runtime/` | Python project: the services (inspector, inference, datasets, tables, camera, tasks), run on the app's own Python and, for project code, the project's | `contracts/` |
| `integrations/runtime-manager`, `integrations/git`, `integrations/devtools` | Rust libraries, one per outside tool: uv, interpreters and Ruff; Git; language servers and debuggers | `crates/supervisor` |
| `contracts/` | the interfaces between the host and the Python services (`.proto`) | |
| `docs/`, `scripts/` | documentation; all developer scripts (`scripts/dev.py <command> [project]`) | |

There is no top-level Cargo or pnpm workspace and no top-level `.gitignore`: every project has its own
manifest, lock file, `.gitignore` and README, and builds and tests alone. `scripts/dev.py` runs
`setup | gen | format | lint | test | build` for all of them or for the ones you name.
`scripts/check_boundaries.py` fails when a project reaches into another one it does not declare a
dependency on (CI runs it).

## Quick start

Needs Rust (stable), Node 24 and pnpm, [uv](https://docs.astral.sh/uv/) and Python 3.12.

```sh
python3.12 scripts/dev.py setup     # every project; or name some: scripts/dev.py test crates/supervisor
python3.12 scripts/dev.py test
python3.12 scripts/dev.py run       # the Tauri app, with hot reload (tells it where runtime/ is)
python3 desktop-stable/scripts/dev.py run   # the Flutter app (builds crates/studio-bridge first; needs Flutter)
```

## Models

| Format | Inspect | Tensor values | Run in the playground |
|--------|---------|---------------|-----------------------|
| ONNX `.onnx` | graph | initializers | yes |
| TensorFlow Lite `.tflite` | graph | constants | yes |
| PyTorch `.pt` `.pth` `.bin` | weights only | yes | no |
| SafeTensors `.safetensors` | weights only | yes | no |
| GGUF `.gguf` | weights only | yes | chat |
| NumPy `.npy` `.npz` | weights only | yes | no |

A file of weights (PyTorch state dict, SafeTensors) can be made runnable: **Make runnable (ONNX)** loads it into one of the structures the app can build (ResNet, MobileNet, EfficientNet, a small CNN) and writes `artifacts/models/<name>.onnx`. Only its numbers are read; nothing in the file runs ([phase 12](docs/rewrite/phase-12.md)).

Opening a model never runs code from it. PyTorch files are read without
unpickling, and full pickled models are refused. You can choose to convert a
full pickled model to ONNX, which does run its code, after a warning and in a
sandbox (not on Windows). GGUF files are loaded by llama.cpp, also in a sandbox. Details:
[model viewer and formats](docs/rewrite/phase-7f.md), [playground](docs/rewrite/phase-8.md).

**Playground:** open a runnable model and choose **Playground** (also in the
Runtime menu and the palette) to try it with an image, the camera, text or raw
tensors.

## Using it

- **Command palette:** `Cmd/Ctrl+K`. Every menu action is also a palette command.
- **Menus:** native menu bar on macOS; an in-window menu bar on Windows and Linux.
- **Files:** switch the explorer to **Files** to open any project file in a read-only tab. ML Studio never edits your project files from there.
- **Settings:** Settings opens from the status bar or `Cmd/Ctrl+,`. Theme, startup
  and update preferences are remembered between launches.

## Documents

- [Setup and developer commands](docs/development/setup.md)
- [Architecture](docs/rewrite/architecture.md) and [known limits per phase](docs/rewrite/README.md)
- [Decisions and open questions](DECISIONS.md)
- [Rewrite: architecture, phases, security](docs/rewrite/README.md)
